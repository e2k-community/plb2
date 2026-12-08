#!/usr/bin/env bash

usage="Usage: $0 [--labels 'подпись1,подпись2,...'] [--map <файл>] [--versions-from 1,2,...] [--platforms 'имя1,имя2,...'] <results_json_file_1> <results_json_file_2> [<results_json_file_3> ...] <test_name>"

# --labels: свои подписи прогонов через запятую (например, 'Эльбрус 8С2,LoongArch 3A6000-HV,x86-64 Ryzen 5 PRO 5650G'),
# по умолчанию подпись берется из имени файла.
# --map: файл соответствий языков, строки вида "ключ = Подпись на оси [| инструмент]" (# — комментарий).
# С инструментом версия пишется через дефис внутри скобок: "C | lcc" и "C | gcc" -> "C (lcc-1.31 / gcc-14)",
# без него — к подписи: "Python" -> "Python-3.12". Хвост подписи "~..." не печатается и только
# разделяет колонки с одинаковым названием ("C~clang | clang" -> "C (clang-21.1)").
# Ключи с одинаковой подписью сводятся в одну колонку (c-lcc-1.31.05 и c-gcc -> "C"),
# подпись "-" убирает язык с графика; колонки идут в порядке файла, языки не из файла —
# после них по алфавиту.
# Языки, которые есть только в одном файле, на график не попадают: сравнивать их не с чем.
# --platforms: короткие имена платформ по файлам (например, 'e2kv5,la64,x86'). Если у колонки без
# инструмента версии разные, после каждой версии в скобках — платформы, где она стоит:
# "Node.js-18 (e2kv5) / 22 (la64, x86)"; у колонок с инструментом название отделяется
# двоеточием: "C: lcc-1.31 (e2kv5) / gcc-14 (la64, x86)". Одна версия на всех платформах
# пишется без них. Без опции платформы не пишутся.
# --versions-from: номера файлов (с 1), из которых берутся версии для подписей колонок,
# например 1,2 — если версии в остальных прогонах считаются такими же; по умолчанию из всех
labels_arg="" map_file="" versions_from="" platforms_arg=""
while (( $# )); do
    case "$1" in
        --labels) labels_arg="$2"; shift 2 ;;
        --labels=*) labels_arg="${1#*=}"; shift ;;
        --map) map_file="$2"; shift 2 ;;
        --map=*) map_file="${1#*=}"; shift ;;
        --versions-from) versions_from="$2"; shift 2 ;;
        --versions-from=*) versions_from="${1#*=}"; shift ;;
        --platforms) platforms_arg="$2"; shift 2 ;;
        --platforms=*) platforms_arg="${1#*=}"; shift ;;
        *) break ;;
    esac
done

if [ "$#" -lt 3 ]; then
    echo "$usage"
    exit 1
fi

for tool in jq gnuplot; do
    command -v "$tool" > /dev/null || { echo "Ошибка: не найден $tool"; exit 1; }
done

test_name="${*: -1}"
results_files=()
for f in "${@:1:$#-1}"; do
    [[ -f "$f" ]] || { echo "Ошибка: нет файла $f"; exit 1; }
    results_files+=("$(readlink -f "$f")")
done
n=${#results_files[@]}
if [[ -n "$map_file" ]]; then
    [[ -f "$map_file" ]] || { echo "Ошибка: нет файла $map_file"; exit 1; }
    map_file="$(readlink -f "$map_file")"
fi

# Подпись: часть имени после "article-", иначе имя файла без .json и без
# "results-<дата>-<время>-" (results-20261103-054858-single-core-x86 -> single-core-x86)
label() {
    local name
    name="$(basename "$1" .json)"
    [[ "$name" == *article-* ]] && { echo "${name#*article-}"; return; }
    [[ "$name" =~ ^results-[0-9]{8}-[0-9]{6}-(.+)$ ]] && { echo "${BASH_REMATCH[1]}"; return; }
    echo "${name#results-}"
}
labels=()
if [[ -n "$labels_arg" ]]; then
    IFS=, read -ra labels <<< "$labels_arg"
    (( ${#labels[@]} == n )) || { echo "Ошибка: подписей в --labels ${#labels[@]}, а файлов $n"; exit 1; }
else
    for f in "${results_files[@]}"; do labels+=("$(label "$f")"); done
fi
file_labels=()
for f in "${results_files[@]}"; do file_labels+=("$(label "$f")"); done

# График — в graphs/ рядом с первым JSON или в каталог из PLB_GRAPHS_DIR, tmp — рядом со скриптом
graphs_dir="${PLB_GRAPHS_DIR:-$(dirname "${results_files[0]}")/graphs}"
graphs_dir="$(readlink -m "$graphs_dir")"
cd "$(dirname "$(readlink -f "$0")")" || exit 1
mkdir -p ./tmp "$graphs_dir"
output_file="combined-time-histogram-${test_name}-$(IFS=_; echo "${file_labels[*]}" | sed 's/_/-vs-/g').png"
combined_data_file="./tmp/${test_name}_combined_data.dat"

# Номера файлов для версий (с 0) в виде JSON-массива; пусто — все
ver_runs=$(jq -cn --arg v "$versions_from" --argjson n "$n" \
    'if $v == "" then [range($n)] else $v | split(",") | map(tonumber - 1) end') || exit 1

# Имена платформ для подписей версий (--platforms) в виде JSON-массива; пусто — не пишутся
plat_json=$(jq -cn --arg p "$platforms_arg" --argjson n "$n" \
    'if $p == "" then [] else $p | split(",") end') || exit 1
[[ "$plat_json" == "[]" ]] || (( $(jq length <<< "$plat_json") == n )) \
    || { echo "Ошибка: имен в --platforms $(jq length <<< "$plat_json"), а файлов $n"; exit 1; }

# Соответствия из --map: [[ключ, подпись, инструмент или null], ...] в порядке файла
map_json="[]"
if [[ -n "$map_file" ]]; then
    map_json=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$map_file" \
        | jq -Rn '[inputs | capture("^\\s*(?<k>\\S+)\\s*=\\s*(?<v>[^|]*[^|\\s])\\s*(\\|\\s*(?<t>\\S+))?\\s*$") | [.k, .v, .t]]') || exit 1
fi

# Строка на колонку через табуляцию: подпись с версиями, затем среднее из каждого файла (0, если
# теста нет). Версия — из поля version (первые две части номера: 3.12, 21.1), а у старых
# результатов без него — из имени (python3.12 -> 3.12). Разные версии идут через " / "
# в порядке файлов: "Node.js-18 / 22", "C (lcc-1.31 / gcc-14)"
# Ключ языка в файле — имя без версии, если такой язык в файле один (c-clang-22 и c-clang
# попадают в один столбец), иначе полное имя (несколько версий lcc остаются раздельными);
# затем ключ заменяется подписью из --map
jq -rn --arg test_name "$test_name" --argjson map "$map_json" --argjson ver_runs "$ver_runs" --argjson plat "$plat_json" '
    def base: sub("-?[0-9][0-9.]*$"; "");
    def short_ver: (.version // "") as $v | (.language | test("gcc|nodejs")) as $major | (.language | test("^go(-|$)")) as $go
        | (([$v | match("[0-9]+\\.[0-9]+[0-9a-z.]*"; "g").string] | first)
           // ([$v | match("[0-9]+"; "g").string] | first)
           // (.language | capture("(?<v>[0-9][0-9.]*)$").v)?
           // "")
        | split(".") | .[0:(if $major then 1 else 2 end)] | join(".") | sub("\\.0$"; "") | if $go then sub("rc[0-9]+$"; "") else . end;  # gcc, gfortran и Node.js — только мажорная версия, Go — без rc
    ($map | map({key: .[0], value: .[1]}) | from_entries) as $m
    | ($map | map(select(.[2] != null) | {key: .[0], value: .[2]}) | from_entries) as $tool
    | ($map | map(.[1]) | map(select(. != "-")) | reduce .[] as $l ([]; if index([$l]) then . else . + [$l] end)) as $order
    | def keyed: map({lang: .language, ver: short_ver, avg: (first(.tests[] | select(.test_name == $test_name) | .average) // null)})
                 | map(select(.avg != null))
                 | group_by(.lang | base)
                 | map(if length == 1 then (.[0] | .key = (.lang | base)) else .[] | .key = .lang end)
                 | map(.tool = $tool[.key] | .key = ($m[.key] // .key))
                 | map(select(.key != "-"))
                 | reduce .[] as $e ({}; if has($e.key) then . else .[$e.key] = $e end);
    [inputs | keyed] as $runs
    | ($runs | map(keys) | add | unique) as $all
    | ([$order[] | select(. as $l | $all | index($l))] + ($all - $order | sort))[] as $k
    # Язык, замеренный только на одной платформе, сравнивать не с чем — на график не выводим
    | select([$runs[] | select(has($k))] | length >= 2)
    | ([$ver_runs[] as $i | $runs[$i]] | map(.[$k] // empty | select(.ver != ""))) as $ent
    | ($ent | map(if .tool then .tool + "-" + .ver else .ver end)
            | reduce .[] as $v ([]; if index([$v]) then . else . + [$v] end)) as $vlist
    # С --platforms, если версии в колонке разные, после каждой — платформы, где она стоит:
    # "Node.js-18 (e2kv5) / 22 (la64, x86)", "C: lcc-1.31 (e2kv5) / gcc-14 (la64, x86)";
    # одна версия на всех ("C (clang-21.1)", "Python-3.12") пишется без платформ
    | ($ent | any(.tool)) as $tooled
    | (($plat | length) > 0 and ($vlist | length) > 1) as $with_plat
    | (if $with_plat
       then $vlist | map(. as $v | . + " (" + ([range($runs | length) as $i
                | ($runs[$i][$k] // null) as $e | select($e != null and $e.ver != "")
                | select((if $e.tool then $e.tool + "-" + $e.ver else $e.ver end) == $v)
                | $plat[$i]] | join(", ")) + ")")
       else $vlist end | join(" / ")) as $vers
    | ($k | sub("~.*$"; "")) as $name
    | (if $vers == "" then $name
       elif $tooled and $with_plat then $name + ": " + $vers
       elif $tooled then $name + " (" + $vers + ")"
       else $name + "-" + $vers end) as $tick
    | ([$tick] + ($runs | map(.[$k].avg // 0 | tostring))) | join("\t")
' "${results_files[@]}" > "$combined_data_file" || exit 1

[[ -s "$combined_data_file" ]] || { echo "Нет данных для теста '$test_name'"; exit 1; }

# Общее оформление (цвета Трамплин Электроникс, шрифт, заголовок с плашкой) — graphs-style.sh.
# Ряды — фирменный красный, графит и нейтральный серый (дальше темно- и светло-красный);
# подписи серого ряда — темнее, чтобы читались на фоне
. ./graphs-style.sh

# Место под подписи языков (повернуты на 30°): по самой длинной подписи, в высотах строки.
# Картинка на столько же выше, чтобы область графика не сжималась
max_label=$(cut -f1 "$combined_data_file" | awk '{ n = length($0); if (n > m) m = n } END { print m + 0 }')
# (подпись в 51 символ занимает под осью ~240 px, строка отступа gnuplot — ~30 px)
bmargin=$(awk -v n="$max_label" 'BEGIN { b = int(n * 0.16 + 1.5); print (b < 7 ? 7 : b) }')
gp_height=$(( gp_height + (bmargin - 7) * 30 ))
colors=("$color_red" "#3c3c3c" "#a6a6a6" "#7a0512" "#e8838e" "#6e6e6e")
label_colors=("$color_red" "#3c3c3c" "#6e6e6e" "#7a0512" "$color_red" "#3c3c3c")
# Подписи значений над столбцами — полужирные (вертикальные, поэтому место по ширине есть)
fontsize="14"
# Ширина столбца и сдвиги: n столбцов на язык занимают 0.8 деления оси
width=$(awk -v n="$n" 'BEGIN { printf "%.4f", 0.8 / n }')

# Подпись над столбцом — вертикальная, чтобы не наезжала на соседние; от 100 — целое число
plot_cmds=()
for (( i = 0; i < n; i++ )); do
    col=$(( i + 2 ))
    off=$(awk -v i="$i" -v n="$n" -v w="$width" 'BEGIN { printf "%.4f", (i - (n - 1) / 2) * w }')
    color="${colors[i % ${#colors[@]}]}"
    lcolor="${label_colors[i % ${#label_colors[@]}]}"
    xtic=""
    (( i == 0 )) && xtic=":xtic(1)"
    plot_cmds+=("'$combined_data_file' using (column(0) + $off):(column($col)==0?1e-10:column($col))$xtic title '${labels[i]}' with boxes lc rgb '$color'")
    plot_cmds+=("'' using (column(0) + $off):(column($col)==0?1e-10:column($col)):(column($col)==0?'':(column($col)>=100?sprintf('%.0f', column($col)):sprintf('%.1f', column($col)))) with labels rotate by 90 left offset char 0,0.4 tc rgb '$lcolor' font '$font:Bold,$fontsize' notitle")
done
plot_line=$(IFS=,; echo "${plot_cmds[*]}")

# Верх оси Y с запасом под вертикальные подписи самых высоких столбцов и легенду в правом
# верхнем углу (в 25 раз выше максимума — на логарифмической шкале это около 1,4 деления)
ymax=$(awk -F'\t' '{ for (i = 2; i <= NF; i++) if ($i > m) m = $i } END { printf "%g", m * 25 }' "$combined_data_file")

# Сетка только горизонтальная, по основным делениям (1, 10, 100...): вертикальные линии
# резали бы группы столбцов. Подписи языков — под углом 30°, снизу под них оставлено место.
# Легенда — в правом верхнем углу на подложке с бледно-красной рамкой (как на графиках ±σ),
# над столбцами благодаря запасу по оси Y
{
    gp_header "$graphs_dir/$output_file" "$test_name — сравнение архитектур"
    cat << EOF
set datafile separator "\t"
set style fill solid 1.0 noborder
set boxwidth $width absolute

set xtics rotate by -30
set bmargin $bmargin
set ylabel 'Время, с (лог. шкала)' font ",18" textcolor rgb "$color_text"
set key right top opaque box lc rgb "$color_grid_light"

set logscale y
set yrange [0.5:$ymax]
set grid ytics lt 1 lc rgb "$color_grid" lw 1.5 dt (6,4)

plot $plot_line
EOF
} | gnuplot || exit 1

echo "Graph generated: '$graphs_dir/$output_file'."

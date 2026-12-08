#!/usr/bin/env bash

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    echo "Usage: $0 <results_json_file> <test_name> [подпись прогона для заголовка]"
    exit 1
fi

for tool in jq gnuplot; do
    command -v "$tool" > /dev/null || { echo "Ошибка: не найден $tool"; exit 1; }
done

results_file="$(readlink -f "$1")"  # JSON файл с результатами
test_name="$2"     # Название теста
# В имени картинки — имя JSON без "results-", чтобы графики разных прогонов не затирали друг друга
source_name="$(basename "$results_file" .json)"
source_name="${source_name#results-}"
output_file="time-histogram-${test_name}-${source_name}.png"
# Подпись в заголовке: третий аргумент (например, 'Эльбрус 8С2'), иначе имя JSON
run_label="${3:-$source_name}"

# Графики — в graphs/ рядом с JSON или в каталог из PLB_GRAPHS_DIR, tmp — рядом со скриптом
graphs_dir="${PLB_GRAPHS_DIR:-$(dirname "${results_file}")/graphs}"
graphs_dir="$(readlink -m "$graphs_dir")"
cd "$(dirname "$(readlink -f "$0")")" || exit 1
mkdir -p ./tmp "$graphs_dir"
data_file="./tmp/${test_name}_${source_name}_sorted_data.dat"

# Общее оформление (цвета Трамплин Электроникс, шрифт, заголовок с плашкой) — graphs-style.sh
. ./graphs-style.sh

echo "Processing JSON data from '$results_file' to collect information for '$test_name'..."

# Язык (с версией из поля version, если ее нет в имени: "python-3.12") и среднее время через табуляцию,
# отсортированные по времени; языки без этого теста пропускаются
# PLB_SKIP_LANGS — языки через запятую, которые на график не выводятся (в JSON остаются)
jq -r --arg test_name "$test_name" --arg skip "$PLB_SKIP_LANGS" '
    def short_ver: (.version // "") as $v | (.language | test("gcc|nodejs")) as $major | (.language | test("^go(-|$)")) as $go
        | (([$v | match("[0-9]+\\.[0-9]+[0-9a-z.]*"; "g").string] | first)
           // ([$v | match("[0-9]+"; "g").string] | first)
           // (.language | capture("(?<v>[0-9][0-9.]*)$").v)?
           // "")
        | split(".") | .[0:(if $major then 1 else 2 end)] | join(".") | sub("\\.0$"; "") | if $go then sub("rc[0-9]+$"; "") else . end;  # gcc, gfortran и Node.js — только мажорная версия, Go — без rc
    ($skip | split(",")) as $skip
    | [.[] | select(.language as $l | $skip | index([$l]) | not)
         | {name: (if .version and (.language | test("[0-9]$") | not) then .language + "-" + short_ver else .language end),
            average: (.tests[] | select(.test_name == $test_name) | .average)}
         | select(.average != null)]
    | sort_by(.average)[] | "\(.name)\t\(.average)"
' "$results_file" > "$data_file" || exit 1

# Проверка на наличие данных
if [[ ! -s "$data_file" ]]; then
    echo "No data collected for '$test_name'."
    exit 1
fi

gnuplot_script="./tmp/gnuplot-config-${test_name}-${source_name}.gp"
# Столбцы фирменного красного с полужирными значениями; сетка только горизонтальная,
# по основным делениям; легенды нет — тест и платформа в заголовке
{
    gp_header "$graphs_dir/$output_file" "$test_name — $run_label"
    cat << EOF
set datafile separator "\t"
set style fill solid 1.0 noborder
set boxwidth 0.6
unset key

set xtics rotate by -30
set bmargin 5
set ylabel 'Время, с (лог. шкала)' font ",18" textcolor rgb "$color_text"

set logscale y
set yrange [0.5:*]
set grid ytics lt 1 lc rgb "$color_grid" lw 1.5 dt (6,4)

plot "$data_file" using 2:xtic(1) lc rgb "$color_red" with boxes notitle, \\
     '' using 0:2:(\$2>=100?sprintf('%.0f', \$2):sprintf('%.1f', \$2)) with labels offset 0,0.7 tc rgb "$color_red" font "$font:Bold,15" notitle
EOF
} > "$gnuplot_script"

echo "Gnuplot script saved to '$gnuplot_script'."

gnuplot "$gnuplot_script" || exit 1

echo "Graph generated: '$graphs_dir/$output_file'."

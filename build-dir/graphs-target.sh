#!/usr/bin/env bash

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "Usage: $0 <data_file> [подпись прогона для заголовка]"
  exit 1
fi

for tool in jq gnuplot; do
    command -v "$tool" > /dev/null || { echo "Ошибка: не найден $tool"; exit 1; }
done

data_file="$(readlink -f "$1")"

# Проверка наличия файла данных
if [[ ! -f "$data_file" ]]; then
  echo "Data file '$1' not found!"
  exit 1
fi

# Графики — в graphs/ рядом с JSON или в каталог из PLB_GRAPHS_DIR, tmp — рядом со скриптом
graphs_dir="${PLB_GRAPHS_DIR:-$(dirname "${data_file}")/graphs}"
graphs_dir="$(readlink -m "$graphs_dir")"
cd "$(dirname "$(readlink -f "$0")")" || exit 1
# Раскладка: graphs/<прогон>/<тест>/<язык>.png, где прогон — имя JSON без "results-<дата>-<время>-"
# (results-20261103-124555-single-core-la64 -> single-core-la64), то есть платформа и режим
source_name="$(basename "$data_file" .json)"
if [[ "$source_name" =~ ^results-[0-9]{8}-[0-9]{6}-(.+)$ ]]; then
  source_name="${BASH_REMATCH[1]}"
else
  source_name="${source_name#results-}"
fi

# Подпись платформы в заголовке: второй аргумент (например, 'LoongArch 3A6000-HV'), иначе имя прогона
run_label="${2:-$source_name}"

# Общее оформление (цвета Трамплин Электроникс, шрифт, заголовок с плашкой) — graphs-style.sh.
# Замеры — фирменный красный, среднее — темно-красный (черное сливалось бы с осями), полоса ±σ —
# бледно-красная с пунктирными границами; легенда — в правом верхнем углу на сплошной подложке
. ./graphs-style.sh

# По строке на пару язык/тест: язык, тест, среднее, ст. отклонение, замеры через пробел
# и версия из поля version (первые две части номера) — для заголовка
# PLB_SKIP_LANGS — языки через запятую, для которых графики не строятся (в JSON остаются)
jq -r --arg skip "$PLB_SKIP_LANGS" 'def short_ver: (.version // "") as $v | (.language | test("gcc|nodejs")) as $major | (.language | test("^go(-|$)")) as $go
        | (([$v | match("[0-9]+\\.[0-9]+[0-9a-z.]*"; "g").string] | first)
           // ([$v | match("[0-9]+"; "g").string] | first)
           // (.language | capture("(?<v>[0-9][0-9.]*)$").v)?
           // "")
        | split(".") | .[0:(if $major then 1 else 2 end)] | join(".") | sub("\\.0$"; "") | if $go then sub("rc[0-9]+$"; "") else . end;  # gcc, gfortran и Node.js — только мажорная версия, Go — без rc
       ($skip | split(",")) as $skip
       | .[] | select(.language as $l | $skip | index([$l]) | not) | .language as $lang | (if .version and (.language | test("[0-9]$") | not) then short_ver else "" end) as $ver | .tests[]
       | [$lang, .test_name, .average, .standard_deviation, (.elapsed_times | map(tostring) | join(" ")), $ver]
       | @tsv' "$data_file" |
while IFS=$'\t' read -r language test_name average std_dev elapsed_times version; do
  # Если значения времени пусты, пропускаем тест
  if [[ -z "$elapsed_times" ]]; then
    echo "Skipping test '$test_name' due to missing elapsed_times."
    continue
  fi

  read -r -a times_array <<< "$elapsed_times"
  n=${#times_array[@]}

  mkdir -p "./tmp/$source_name/${test_name// /_}" "$graphs_dir/$source_name/${test_name// /_}"
  gnuplot_script="./tmp/$source_name/${test_name// /_}/${language// /_}.gp"
  output_file="$graphs_dir/$source_name/${test_name// /_}/${language// /_}.png"

  # Границы осей считает сам gnuplot: по Y ±5 ст. отклонений (не ниже 0),
  # при нулевом отклонении ±5% от среднего, чтобы диапазон не был пустым
  {
    gp_header "$output_file" "$test_name — $language${version:+-$version}, $run_label"
    cat <<EOF
set xlabel 'Номер замера' font ",18" textcolor rgb "$color_text"
set ylabel 'Время, с' font ",18" textcolor rgb "$color_text"
set grid xtics ytics lt 1 lc rgb "$color_grid" lw 1.5 dt (6,4)
set xtics 1
set key top right opaque box lc rgb "$color_grid_light"

average = $average
std_dev = $std_dev
pad = std_dev > 0 ? 5 * std_dev : 0.05 * average
y_min = average - pad > 0 ? average - pad : 0
x_max = $n + 0.5

set xrange [0.5:x_max]
set yrange [y_min:average + pad]

# Полоса между average - std_dev и average + std_dev — под сеткой и графиком
set object 1 rectangle from 0.5, average - std_dev to x_max, average + std_dev fc rgb "$color_grid_light" fs solid 1.0 noborder behind

plot average + std_dev with lines lc rgb "$color_grid" lw 2 dt (8,5) title 'Среднее ± стандартное отклонение', \\
     average - std_dev with lines lc rgb "$color_grid" lw 2 dt (8,5) notitle, \\
     average with lines lc rgb "$color_dark_red" lw 2.5 title 'Среднее', \\
     '-' using 1:2 with points pt 7 ps 2.2 lc rgb "$color_red" title 'Замеры'

# Данные замеров
EOF
    for (( i = 0; i < n; i++ )); do
      echo "$(( i + 1 )) ${times_array[i]}"
    done
    echo "e"
  } > "$gnuplot_script"

  # Запуск gnuplot для создания графика
  gnuplot "$gnuplot_script" < /dev/null
  echo "Gnuplot script saved as '$gnuplot_script'. Output saved as '$output_file'."
done

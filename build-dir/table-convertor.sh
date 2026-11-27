#!/bin/bash

for tool in jq; do
    command -v "$tool" > /dev/null || { echo "Ошибка: не найден $tool"; exit 1; }
done

# Значение по умолчанию: включать стандартное отклонение
include_std=1

# Парсинг опций
while [[ "$1" == --* ]]; do
    case "$1" in
        --no-std )
            include_std=0
            shift
            ;;
        * )
            echo "Неизвестная опция: $1"
            echo "Использование: $0 [--no-std] input_file"
            exit 1
    esac
done

input_file=$1
output_file="${1}.md"

# Проверка наличия входного файла
if [ ! -f "$input_file" ]; then
    echo "Использование: $0 [--no-std] input_file"
    exit 1
fi

# Тесты берутся по всем языкам; если у языка теста нет, пишется N/A.
# Погрешность (ст. отклонение) — до 2 знаков после запятой, а если при этом выходит ноль —
# до первой значащей цифры (0.000287 -> 0.0003); среднее — с тем же числом знаков, что и
# погрешность: 1.16732 ± 0.024827 -> 1.17 ± 0.02. Без --no-std среднее — до 2 знаков
jq -r --argjson std "$include_std" '
    # fmt(n): число с ровно n знаками после запятой (без экспоненты)
    def fmt($n): (. * pow(10; $n) | round) as $i
        | ($i | tostring) as $d
        | if $n == 0 then $d
          else ("0" * ($n + 1 - ($d | length)) + $d) as $p
               | $p[0:($p | length) - $n] + "." + $p[($p | length) - $n:]
          end;
    # Сколько знаков нужно погрешности: 2, а для маленьких — до первой значащей цифры
    def err_digits: if . <= 0 or . >= 0.005 then 2 else ([2, (- (log10 | floor))] | max) end;
    ([.[].tests[].test_name] | unique) as $names
    | ("| Language/Tests" + ($names | map(" | \(.) (sec)") | join("")) + " |"),
      ("|---------------" + ($names | map("|--------------------") | join("")) + "|"),
      (.[] | .tests as $tests
        | "| \(.language)"
          + ($names | map(. as $n | $tests | map(select(.test_name == $n)) | first
              | " | " + (if . == null or .average == null then "N/A"
                         elif $std == 1 then (.standard_deviation | err_digits) as $k
                              | "\(.average | fmt($k)) ± \(.standard_deviation | fmt($k))"
                         else "\(.average | fmt(2))" end))
            | join(""))
          + " |")
' "$input_file" > "$output_file" || exit 1

echo "Markdown таблица сохранена в '$output_file'"

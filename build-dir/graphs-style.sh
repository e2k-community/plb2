# Общее оформление графиков в стиле Трамплин Электроникс (https://tramplin.group/):
# фирменный красный, светлый фон, шрифт Roboto, плоский стиль без рамки, заголовок слева
# с красной скошенной плашкой, как перед заголовками на сайте.
# Подключается скриптами graphs-hist.sh, graphs-target.sh и merge-graph.sh.

color_red="#c7071e"
color_bg="#fafafa"
color_text="#1b1b1b"
color_grid="#e09aa1"       # линии сетки — светлый оттенок фирменного красного
color_grid_light="#f2d3d6" # еще светлее — заливки (полоса ±σ)
color_dark_red="#7a0512"   # темно-красный — линии, которые не должны сливаться с черными осями
font="Roboto"
# Один размер у всех графиков: в статье они встают в одну ширину, и шрифт у всех одинаковый
gp_width=1600
gp_height=1000

# gp_header <файл png> <заголовок> — начало gnuplot-скрипта: терминал, заголовок с плашкой,
# оси только слева и снизу. Заголовок не должен содержать одинарных кавычек
gp_header() {
    local out="$1" title="$2"
    # Плашка — параллелограмм 14×26 px со скосом 12 px (как skewX(-26deg) на сайте) в 48 px от
    # левого края и 30 px от верхнего; координаты экрана gnuplot — доли от 0 до 1, y снизу вверх
    awk -v W="$gp_width" -v H="$gp_height" -v out="$out" -v title="$title" \
        -v font="$font" -v red="$color_red" -v text="$color_text" -v bg="$color_bg" 'BEGIN {
        x = 48; top = 30; w = 14; h = 26; s = 12
        yb = 1 - (top + h) / H; yt = 1 - top / H
        printf "set terminal pngcairo enhanced size %d,%d font \"%s,16\" background \"%s\"\n", W, H, font, bg
        printf "set output \"%s\"\n", out
        print  "set encoding utf8"
        printf "set object 1000 polygon from screen %.4f,%.4f to screen %.4f,%.4f to screen %.4f,%.4f to screen %.4f,%.4f to screen %.4f,%.4f fc rgb \"%s\" fs solid 1.0 noborder front\n", \
            x/W, yb, (x+w)/W, yb, (x+w+s)/W, yt, (x+s)/W, yt, x/W, yb, red
        printf "set label 1000 \"%s\" at screen %.4f,%.4f left font \"%s:Bold,24\" tc rgb \"%s\" front\n", \
            title, (x+w+s+16)/W, 1 - (top + h/2) / H, font, text
        print  "set tmargin at screen 0.9"
        printf "set border 3 lc rgb \"%s\" lw 1.2\n", text
        printf "set xtics nomirror textcolor rgb \"%s\" font \",15\"\n", text
        printf "set ytics nomirror textcolor rgb \"%s\" font \",15\"\n", text
        printf "set key textcolor rgb \"%s\" font \",16\"\n", text
    }'
}

<?php
// Добавлено нами (e2k-community), в рамках эксперимента: в оригинальном plb2 этого теста нет.
// Код написан ИИ-ассистентом Claude (Anthropic). Перед тем как опираться на результаты, сверьте ответ теста с версией на C.
// Построчный порт python/bedcov.py без собственных оптимизаций: интервал — массив
// [st, en, max], стандартная сортировка, копия после сортировки, в результат кладутся
// сами интервалы. Ответ должен совпадать с c/bedcov.c
ini_set('memory_limit', '-1'); // 2 млн интервалов-массивов не помещаются в лимит по умолчанию

function iit_index(array &$a): int {
	$n = count($a);
	$last = 0; $last_i = 0; $k = 1;
	for ($i = 0; $i < $n; $i += 2) {
		$a[$i][2] = $a[$i][1];
		$last = $a[$i][2]; $last_i = $i;
	}
	while ((1<<$k) < $n) {
		$i0 = (1<<$k) - 1; $step = 1<<($k+1); $x = 1<<($k-1);
		for ($i = $i0; $i < $n; $i += $step) {
			$end_left = $a[$i - $x][2];
			$end_right = $i + $x < $n ? $a[$i + $x][2] : $last;
			$end = $a[$i][1];
			$a[$i][2] = max($end, $end_left, $end_right);
		}
		$last_i = ($last_i>>$k & 1) == 1 ? $last_i - $x : $last_i + $x;
		if ($last_i < $n && $a[$last_i][2] > $last) $last = $a[$last_i][2];
		++$k;
	}
	return $k - 1;
}

function iit_overlap(array $a, int $max_level, int $start, int $end): array {
	$n = count($a);
	$stack = []; $b = [];
	$stack[] = [$max_level, (1<<$max_level) - 1, 0];
	while (count($stack)) {
		[$k, $x, $w] = array_pop($stack);
		if ($k <= 3) {
			$i0 = $x >> $k << $k;
			$i1 = $i0 + (1<<($k+1)) - 1;
			if ($i1 >= $n) $i1 = $n;
			$i = $i0;
			while ($i < $i1 && $a[$i][0] < $end) {
				if ($start < $a[$i][1]) $b[] = $a[$i];
				$i += 1;
			}
		} elseif ($w == 0) {
			$stack[] = [$k, $x, 1];
			$y = $x - (1<<($k-1));
			if ($y >= $n || $a[$y][2] > $start) $stack[] = [$k - 1, $y, 0];
		} elseif ($x < $n && $a[$x][0] < $end) {
			if ($start < $a[$x][1]) $b[] = $a[$x];
			$stack[] = [$k - 1, $x + (1<<($k-1)), 0];
		}
	}
	return $b;
}

// Все произведения меньше 2^63, поэтому int не переполняется и не становится float
function splitmix32(int &$a): int {
	$a = ($a + 0x9e3779b9) & 0xffffffff;
	$t = $a ^ $a >> 16;
	$t = $t * 0x21f0aaad & 0xffffffff;
	$t = $t ^ $t >> 15;
	$t = $t * 0x735a2d97 & 0xffffffff;
	return $t ^ $t >> 15;
}

function gen_intv(int $n, int &$x, int $bit_st, int $bit_len): array {
	$mask_st = (1<<$bit_st) - 1; $mask_len = (1<<$bit_len) - 1;
	$a = [];
	for ($i = 0; $i < $n; ++$i) {
		$st = splitmix32($x) & $mask_st;
		$l = splitmix32($x) & $mask_len;
		$a[] = [$st, $st + $l, 0];
	}
	return $a;
}

$bit_st = 28; $bit_len = 14; $x = 11;
$n = $argc > 1 ? (int)$argv[1] : 1000000;
$a1_raw = gen_intv($n, $x, $bit_st, $bit_len);
usort($a1_raw, function ($p, $q) { return $p[0] <=> $q[0]; });
// Копия после сортировки, как в python/bedcov.py
$a1 = [];
for ($i = 0; $i < count($a1_raw); ++$i) $a1[] = [$a1_raw[$i][0], $a1_raw[$i][1], $a1_raw[$i][2]];
$a2 = gen_intv($n, $x, $bit_st, $bit_len);
$max_level = iit_index($a1);
$tot_cov = 0;
for ($i = 0; $i < count($a2); ++$i) {
	$cov = 0; $cov_st = 0; $cov_en = 0;
	$st1 = $a2[$i][0]; $en1 = $a2[$i][1];
	$b = iit_overlap($a1, $max_level, $st1, $en1);
	foreach ($b as $item) {
		$st0 = $item[0]; $en0 = $item[1];
		if ($st0 < $st1) $st0 = $st1;
		if ($en0 > $en1) $en0 = $en1;
		if ($st0 > $cov_en) {
			$cov += $cov_en - $cov_st;
			$cov_st = $st0; $cov_en = $en0;
		} elseif ($cov_en < $en0) {
			$cov_en = $en0;
		}
	}
	$cov += $cov_en - $cov_st;
	$tot_cov += $cov;
}
echo $tot_cov, "\n";
?>

#!/usr/bin/env perl

# Добавлено нами (e2k-community), в рамках эксперимента: в оригинальном plb2 этого теста нет.
# Код написан ИИ-ассистентом Claude (Anthropic). Перед тем как опираться на результаты, сверьте ответ теста с версией на C.
# Построчный порт python/bedcov.py без собственных оптимизаций; ответ должен совпадать с c/bedcov.c

use strict;
use warnings;

# Интервал: [start, end, max end в поддереве]
sub iit_index {
	my ($a) = @_;
	my $n = scalar(@$a);
	my ($last, $last_i, $k) = (0, 0, 1);
	for (my $i = 0; $i < $n; $i += 2) {
		$last = $a->[$i][2] = $a->[$i][1];
		$last_i = $i;
	}
	while ((1<<$k) < $n) {
		my ($i0, $step, $x) = ((1<<$k) - 1, 1<<($k+1), 1<<($k-1));
		for (my $i = $i0; $i < $n; $i += $step) {
			my $end_left = $a->[$i - $x][2];
			my $end_right = $i + $x < $n ? $a->[$i + $x][2] : $last;
			my $end = $a->[$i][1];
			$end = $end_left if $end_left > $end;
			$end = $end_right if $end_right > $end;
			$a->[$i][2] = $end;
		}
		$last_i = ($last_i>>$k & 1) ? $last_i - $x : $last_i + $x;
		$last = $a->[$last_i][2] if $last_i < $n && $a->[$last_i][2] > $last;
		++$k;
	}
	return $k - 1;
}

sub iit_overlap {
	my ($a, $max_level, $start, $end) = @_;
	my $n = scalar(@$a);
	my @b;
	my @stack = ([$max_level, (1<<$max_level) - 1, 0]);
	while (@stack) {
		my ($k, $x, $w) = @{pop(@stack)};
		if ($k <= 3) {
			my $i0 = $x >> $k << $k;
			my $i1 = $i0 + (1<<($k+1)) - 1;
			$i1 = $n if $i1 >= $n;
			for (my $i = $i0; $i < $i1 && $a->[$i][0] < $end; ++$i) {
				push(@b, $a->[$i]) if $start < $a->[$i][1];
			}
		} elsif ($w == 0) {
			push(@stack, [$k, $x, 1]);
			my $y = $x - (1<<($k-1));
			push(@stack, [$k - 1, $y, 0]) if $y >= $n || $a->[$y][2] > $start;
		} elsif ($x < $n && $a->[$x][0] < $end) {
			push(@b, $a->[$x]) if $start < $a->[$x][1];
			push(@stack, [$k - 1, $x + (1<<($k-1)), 0]);
		}
	}
	return \@b;
}

# Все произведения меньше 2^63, поэтому хватает обычной 64-битной арифметики
sub splitmix32 {
	my ($a) = @_;
	return sub {
		$a = ($a + 0x9e3779b9) & 0xffffffff;
		my $t = $a ^ $a >> 16;
		$t = $t * 0x21f0aaad & 0xffffffff;
		$t = $t ^ $t >> 15;
		$t = $t * 0x735a2d97 & 0xffffffff;
		return $t ^ $t >> 15;
	};
}

sub gen_intv {
	my ($n, $rng, $bit_st, $bit_len) = @_;
	my ($mask_st, $mask_len) = ((1<<$bit_st) - 1, (1<<$bit_len) - 1);
	my @a;
	for (1 .. $n) {
		my $st = $rng->() & $mask_st;
		my $l = $rng->() & $mask_len;
		push(@a, [$st, $st + $l, 0]);
	}
	return \@a;
}

my ($bit_st, $bit_len, $seed) = (28, 14, 11);
my $n = $ARGV[0] || 1000000;
my $rng = splitmix32($seed);
my @a1_raw = sort { $a->[0] <=> $b->[0] } @{gen_intv($n, $rng, $bit_st, $bit_len)};
# Копия после сортировки, как в python/bedcov.py
my @a1 = map { [@$_] } @a1_raw;
my $a2 = gen_intv($n, $rng, $bit_st, $bit_len);
my $max_level = iit_index(\@a1);
my $tot_cov = 0;
for my $q (@$a2) {
	my ($cov, $cov_st, $cov_en) = (0, 0, 0);
	my ($st1, $en1) = ($q->[0], $q->[1]);
	for my $item (@{iit_overlap(\@a1, $max_level, $st1, $en1)}) {
		my ($st0, $en0) = ($item->[0], $item->[1]);
		$st0 = $st1 if $st0 < $st1;
		$en0 = $en1 if $en0 > $en1;
		if ($st0 > $cov_en) {
			$cov += $cov_en - $cov_st;
			($cov_st, $cov_en) = ($st0, $en0);
		} elsif ($cov_en < $en0) {
			$cov_en = $en0;
		}
	}
	$cov += $cov_en - $cov_st;
	$tot_cov += $cov;
}
print "$tot_cov\n";

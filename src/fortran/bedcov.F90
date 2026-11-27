! Добавлено нами (e2k-community), в рамках эксперимента: в оригинальном plb2 этого теста нет.
! Код написан ИИ-ассистентом Claude (Anthropic). Перед тем как опираться на результаты, сверьте ответ теста с версией на C.
! Построчный порт c/bedcov.c без собственных оптимизаций: та же структура интервала
! (st, en, max, data), та же радикс-сортировка, найденные интервалы копируются в буфер,
! как в C. Ответ должен совпадать с c/bedcov.c
MODULE iitree
    USE, INTRINSIC :: ISO_FORTRAN_ENV
    IMPLICIT NONE
    PRIVATE
    PUBLIC :: intv_t, splitmix32, gen_intv, iit_index, iit_overlap

    TYPE intv_t
        INTEGER(KIND=INT64) :: st, en, mx, data
    END TYPE intv_t

    INTEGER(KIND=INT64), PARAMETER :: MASK32 = INT(Z'FFFFFFFF', INT64)
    INTEGER, PARAMETER :: RS_MIN_SIZE = 64, RS_MAX_BITS = 8
CONTAINS
    !**************
    !* Radix sort *
    !**************
    ! Интервалы a(beg:end-1), как [beg, end) в C

    SUBROUTINE rs_insertsort(a, beg, end)
        TYPE(intv_t), INTENT(INOUT) :: a(0:)
        INTEGER, INTENT(IN) :: beg, end
        TYPE(intv_t) :: tmp
        INTEGER :: i, j
        DO i = beg + 1, end - 1
            IF (a(i)%st < a(i-1)%st) THEN
                tmp = a(i)
                j = i
                DO WHILE (j > beg)
                    IF (tmp%st >= a(j-1)%st) EXIT
                    a(j) = a(j-1)
                    j = j - 1
                END DO
                a(j) = tmp
            END IF
        END DO
    END SUBROUTINE rs_insertsort

    RECURSIVE SUBROUTINE rs_sort(a, beg, end, n_bits, s_in)
        TYPE(intv_t), INTENT(INOUT) :: a(0:)
        INTEGER, INTENT(IN) :: beg, end, n_bits, s_in
        INTEGER :: bb(0:ISHFT(1, RS_MAX_BITS)-1), be(0:ISHFT(1, RS_MAX_BITS)-1) ! начало и конец корзин
        TYPE(intv_t) :: tmp, swap
        INTEGER :: size, i, k, l, s
        INTEGER(KIND=INT64) :: m
        size = ISHFT(1, n_bits)
        m = size - 1
        s = s_in
        bb(0:size-1) = beg
        be(0:size-1) = beg
        DO i = beg, end - 1
            k = INT(IAND(ISHFT(a(i)%st, -s), m))
            be(k) = be(k) + 1
        END DO
        DO k = 1, size - 1
            be(k) = be(k) + be(k-1) - beg
            bb(k) = be(k-1)
        END DO
        k = 0
        DO WHILE (k < size)
            IF (bb(k) /= be(k)) THEN
                l = INT(IAND(ISHFT(a(bb(k))%st, -s), m))
                IF (l /= k) THEN
                    tmp = a(bb(k))
                    DO
                        swap = tmp
                        tmp = a(bb(l))
                        a(bb(l)) = swap
                        bb(l) = bb(l) + 1
                        l = INT(IAND(ISHFT(tmp%st, -s), m))
                        IF (l == k) EXIT
                    END DO
                    a(bb(k)) = tmp
                    bb(k) = bb(k) + 1
                ELSE
                    bb(k) = bb(k) + 1
                END IF
            ELSE
                k = k + 1
            END IF
        END DO
        bb(0) = beg
        DO k = 1, size - 1
            bb(k) = be(k-1)
        END DO
        IF (s /= 0) THEN
            IF (s > n_bits) THEN
                s = s - n_bits
            ELSE
                s = 0
            END IF
            DO k = 0, size - 1
                IF (be(k) - bb(k) > RS_MIN_SIZE) THEN
                    CALL rs_sort(a, bb(k), be(k), n_bits, s)
                ELSE IF (be(k) - bb(k) > 1) THEN
                    CALL rs_insertsort(a, bb(k), be(k))
                END IF
            END DO
        END IF
    END SUBROUTINE rs_sort

    SUBROUTINE radix_sort(a, beg, end)
        TYPE(intv_t), INTENT(INOUT) :: a(0:)
        INTEGER, INTENT(IN) :: beg, end
        IF (end - beg <= RS_MIN_SIZE) THEN
            CALL rs_insertsort(a, beg, end)
        ELSE
            CALL rs_sort(a, beg, end, RS_MAX_BITS, (8 - 1) * RS_MAX_BITS) ! ключ 8 байт, как в C
        END IF
    END SUBROUTINE radix_sort

    !**************
    !* splitmix32 *
    !**************
    ! В Fortran нет беззнаковых, поэтому uint32_t эмулируется маской 32 бит.
    ! Все произведения меньше 2^63, поэтому хватает знаковой 64-битной арифметики
    INTEGER(KIND=INT64) FUNCTION splitmix32(x) RESULT(z)
        INTEGER(KIND=INT64), INTENT(INOUT) :: x
        x = IAND(x + INT(Z'9E3779B9', INT64), MASK32)
        z = IAND(IEOR(x, ISHFT(x, -16)) * INT(Z'21F0AAAD', INT64), MASK32)
        z = IAND(IEOR(z, ISHFT(z, -15)) * INT(Z'735A2D97', INT64), MASK32)
        z = IEOR(z, ISHFT(z, -15))
    END FUNCTION splitmix32

    !**********
    !* IITree *
    !**********

    INTEGER FUNCTION iit_index(n, a) RESULT(max_level)
        INTEGER, INTENT(IN) :: n
        TYPE(intv_t), INTENT(INOUT) :: a(0:)
        INTEGER :: i, last_i, k, x, i0, step
        INTEGER(KIND=INT64) :: last, el, er, e
        max_level = -1
        IF (n == 0) RETURN
        CALL radix_sort(a, 0, n)
        last = 0
        last_i = 0
        DO i = 0, n - 1, 2
            last_i = i
            a(i)%mx = a(i)%en
            last = a(i)%mx
        END DO
        k = 1
        DO WHILE (ISHFT(1, k) <= n)
            x = ISHFT(1, k-1)
            i0 = ISHFT(x, 1) - 1
            step = ISHFT(x, 2)
            DO i = i0, n - 1, step
                el = a(i - x)%mx
                IF (i + x < n) THEN
                    er = a(i + x)%mx
                ELSE
                    er = last
                END IF
                e = a(i)%en
                IF (el > e) e = el
                IF (er > e) e = er
                a(i)%mx = e
            END DO
            IF (IAND(ISHFT(last_i, -k), 1) /= 0) THEN
                last_i = last_i - x
            ELSE
                last_i = last_i + x
            END IF
            IF (last_i < n) THEN
                IF (a(last_i)%mx > last) last = a(last_i)%mx
            END IF
            k = k + 1
        END DO
        max_level = k - 1
    END FUNCTION iit_index

    ! Найденные интервалы копируются в b(0:n_b-1); b растет как в C (m_b += m_b/2 + 16)
    SUBROUTINE iit_overlap(n, a, max_level, st, en, b, n_b)
        INTEGER, INTENT(IN) :: n, max_level
        TYPE(intv_t), INTENT(IN) :: a(0:)
        INTEGER(KIND=INT64), INTENT(IN) :: st, en
        TYPE(intv_t), ALLOCATABLE, INTENT(INOUT) :: b(:)
        INTEGER, INTENT(OUT) :: n_b
        INTEGER :: sx(64), sk(64), sw(64)
        INTEGER :: t, x, k, w, i, i0, i1, y
        n_b = 0
        t = 1
        sx(1) = ISHFT(1, max_level) - 1
        sk(1) = max_level
        sw(1) = 0
        DO WHILE (t > 0)
            x = sx(t); k = sk(t); w = sw(t)
            t = t - 1
            IF (k <= 3) THEN
                i0 = ISHFT(ISHFT(x, -k), k)
                i1 = i0 + ISHFT(1, k+1) - 1
                IF (i1 >= n) i1 = n
                i = i0
                DO WHILE (i < i1)
                    IF (a(i)%st >= en) EXIT
                    IF (st < a(i)%en) CALL push_back(a(i))
                    i = i + 1
                END DO
            ELSE IF (w == 0) THEN
                y = x - ISHFT(1, k-1)
                t = t + 1
                sx(t) = x; sk(t) = k; sw(t) = 1
                IF (y >= n) THEN
                    t = t + 1
                    sx(t) = y; sk(t) = k - 1; sw(t) = 0
                ELSE IF (a(y)%mx > st) THEN
                    t = t + 1
                    sx(t) = y; sk(t) = k - 1; sw(t) = 0
                END IF
            ELSE IF (x < n) THEN
                IF (a(x)%st < en) THEN
                    IF (st < a(x)%en) CALL push_back(a(x))
                    t = t + 1
                    sx(t) = x + ISHFT(1, k-1); sk(t) = k - 1; sw(t) = 0
                END IF
            END IF
        END DO
    CONTAINS
        SUBROUTINE push_back(v)
            TYPE(intv_t), INTENT(IN) :: v
            TYPE(intv_t), ALLOCATABLE :: nb(:)
            IF (n_b == SIZE(b)) THEN
                ALLOCATE(nb(0:SIZE(b) + SIZE(b)/2 + 16 - 1))
                nb(0:n_b-1) = b(0:n_b-1)
                CALL MOVE_ALLOC(nb, b)
            END IF
            b(n_b) = v
            n_b = n_b + 1
        END SUBROUTINE push_back
    END SUBROUTINE iit_overlap

    !*****************
    !* main function *
    !*****************

    SUBROUTINE gen_intv(n, x, bit_st, bit_len, a)
        INTEGER, INTENT(IN) :: n, bit_st, bit_len
        INTEGER(KIND=INT64), INTENT(INOUT) :: x
        TYPE(intv_t), INTENT(OUT) :: a(0:)
        INTEGER(KIND=INT64) :: mask_st, mask_len
        INTEGER :: i
        mask_st = ISHFT(1_INT64, bit_st) - 1
        mask_len = ISHFT(1_INT64, bit_len) - 1
        DO i = 0, n - 1
            a(i)%st = IAND(splitmix32(x), mask_st)
            a(i)%en = a(i)%st + IAND(splitmix32(x), mask_len)
            a(i)%mx = 0
            a(i)%data = i
        END DO
    END SUBROUTINE gen_intv
END MODULE iitree

PROGRAM bedcov
    USE, INTRINSIC :: ISO_FORTRAN_ENV
    USE iitree
    IMPLICIT NONE
    INTEGER, PARAMETER :: bit_st = 28, bit_len = 14
    INTEGER :: n, max_level, j, i, n_b
    INTEGER(KIND=INT64) :: x, tot_cov, cov, cov_st, cov_en, st0, en0, st1, en1
    TYPE(intv_t), ALLOCATABLE :: a1(:), a2(:), b(:)
    CHARACTER(LEN=32) :: arg

    n = 1000000
    IF (COMMAND_ARGUMENT_COUNT() > 0) THEN
        CALL GET_COMMAND_ARGUMENT(1, arg)
        READ(arg, *) n
    END IF
    x = 11
    ALLOCATE(a1(0:n-1), a2(0:n-1), b(0:-1))
    CALL gen_intv(n, x, bit_st, bit_len, a1)
    CALL gen_intv(n, x, bit_st, bit_len, a2)
    max_level = iit_index(n, a1)
    tot_cov = 0
    DO j = 0, n - 1
        st0 = a2(j)%st
        en0 = a2(j)%en
        cov = 0
        CALL iit_overlap(n, a1, max_level, st0, en0, b, n_b)
        IF (n_b == 0) CYCLE
        cov_st = MERGE(b(0)%st, st0, b(0)%st > st0)
        cov_en = MERGE(b(0)%en, en0, b(0)%en < en0)
        DO i = 1, n_b - 1
            st1 = MERGE(b(i)%st, st0, b(i)%st > st0)
            en1 = MERGE(b(i)%en, en0, b(i)%en < en0)
            IF (st1 > cov_en) THEN
                cov = cov + cov_en - cov_st
                cov_st = st1
                cov_en = en1
            ELSE
                cov_en = MERGE(cov_en, en1, cov_en > en1)
            END IF
        END DO
        cov = cov + cov_en - cov_st
        tot_cov = tot_cov + cov
    END DO
    DEALLOCATE(a1, a2)
    PRINT '(I0)', tot_cov
END PROGRAM bedcov

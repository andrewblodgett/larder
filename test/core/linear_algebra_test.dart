import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/linear_algebra.dart';

void main() {
  // A = [[4, 2], [2, 3]]: det 8, and A [1, 2]ᵀ = [8, 8]ᵀ.
  final a = [
    [4.0, 2.0],
    [2.0, 3.0],
  ];

  test('solves a system', () {
    final x = Cholesky(a).solve([8, 8]);
    expect(x[0], closeTo(1, 1e-12));
    expect(x[1], closeTo(2, 1e-12));
  });

  test('log-determinant', () {
    expect(Cholesky(a).logDeterminant, closeTo(math.log(8), 1e-12));
  });

  test('refuses a matrix that is not positive definite', () {
    expect(
      () => Cholesky([
        [1.0, 2.0],
        [2.0, 1.0],
      ]),
      throwsArgumentError,
    );
  });

  test('triangular solves give samples with the inverse as covariance', () {
    // Lᵀ x = y and L y = b compose to A x = b, and xᵀA⁻¹x matches.
    final factor = Cholesky(a);
    final x = factor.solveUpper(factor.solveLower([8, 8]));
    expect(x[0], closeTo(1, 1e-12));
    expect(x[1], closeTo(2, 1e-12));
    // A⁻¹ = [[3, -2], [-2, 4]] / 8, so [1, 1] A⁻¹ [1, 1]ᵀ = 3/8.
    expect(factor.inverseQuadratic([1, 1]), closeTo(3 / 8, 1e-12));
  });

  group('symmetric eigen', () {
    test('a 2 × 2 by hand', () {
      // [[2, 1], [1, 2]] has eigenvalues 3 and 1, along (1, 1) and (1, -1).
      final eigen = symmetricEigen([
        [2.0, 1.0],
        [1.0, 2.0],
      ]);
      expect(eigen.values[0], closeTo(3, 1e-12));
      expect(eigen.values[1], closeTo(1, 1e-12));
      expect(eigen.vectors[0][0].abs(), closeTo(math.sqrt1_2, 1e-12));
      expect(eigen.vectors[0][0] * eigen.vectors[0][1], greaterThan(0));
    });

    test('a random 40 × 40: A v = λ v, orthonormal, largest first', () {
      const n = 40;
      final random = math.Random(3);
      final b = [
        for (var i = 0; i < n; i++) [for (var j = 0; j < n; j++) random.nextDouble() - 0.5],
      ];
      // BᵀB is symmetric, with a spread of eigenvalues.
      final m = [
        for (var i = 0; i < n; i++)
          [
            for (var j = 0; j < n; j++)
              [for (var k = 0; k < n; k++) b[k][i] * b[k][j]].reduce((x, y) => x + y),
          ],
      ];
      final eigen = symmetricEigen(m);
      for (var k = 0; k < n; k++) {
        final v = eigen.vectors[k];
        for (var i = 0; i < n; i++) {
          expect(dot(m[i], v), closeTo(eigen.values[k] * v[i], 1e-9));
        }
        expect(dot(v, v), closeTo(1, 1e-9));
        if (k > 0) {
          expect(dot(v, eigen.vectors[k - 1]), closeTo(0, 1e-9));
          expect(eigen.values[k], lessThanOrEqualTo(eigen.values[k - 1]));
        }
      }
    });

    test('a 1 × 1 and a diagonal matrix', () {
      expect(
        symmetricEigen([
          [5.0],
        ]).values,
        [5.0],
      );
      final eigen = symmetricEigen([
        [1.0, 0.0, 0.0],
        [0.0, 3.0, 0.0],
        [0.0, 0.0, 2.0],
      ]);
      expect(eigen.values, [3.0, 2.0, 1.0]);
    });
  });
}

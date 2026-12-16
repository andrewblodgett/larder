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
}

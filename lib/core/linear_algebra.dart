/// The little linear algebra the models need: symmetric positive definite
/// matrices, factored by Cholesky (A = L Lᵀ) to solve systems and to get
/// log-determinants, which Bayesian evidence needs.
///
/// Matrices are lists of rows. Sizes here are small (a few hundred at most),
/// so plain loops are fast enough and easy to check.
library;

import 'dart:math' as math;

typedef Matrix = List<List<double>>;
typedef Vector = List<double>;

Matrix zeros(int n, [int? m]) => [for (var i = 0; i < n; i++) List<double>.filled(m ?? n, 0)];

/// The Cholesky factor of a symmetric positive definite matrix.
class Cholesky {
  /// Factors [a]. Throws [ArgumentError] if it is not positive definite.
  factory Cholesky(Matrix a) {
    final n = a.length;
    final l = zeros(n);
    for (var j = 0; j < n; j++) {
      var diagonal = a[j][j];
      for (var k = 0; k < j; k++) {
        diagonal -= l[j][k] * l[j][k];
      }
      if (diagonal <= 0 || diagonal.isNaN) {
        throw ArgumentError('matrix is not positive definite');
      }
      final ljj = math.sqrt(diagonal);
      l[j][j] = ljj;
      for (var i = j + 1; i < n; i++) {
        var sum = a[i][j];
        for (var k = 0; k < j; k++) {
          sum -= l[i][k] * l[j][k];
        }
        l[i][j] = sum / ljj;
      }
    }
    return Cholesky._(l);
  }

  Cholesky._(this._l);

  final Matrix _l;

  /// log det A = 2 Σ log Lᵢᵢ.
  double get logDeterminant {
    var sum = 0.0;
    for (var i = 0; i < _l.length; i++) {
      sum += math.log(_l[i][i]);
    }
    return 2 * sum;
  }

  /// x with A x = b: forward substitution with L, then back with Lᵀ.
  Vector solve(Vector b) {
    final n = _l.length;
    final y = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      var sum = b[i];
      for (var k = 0; k < i; k++) {
        sum -= _l[i][k] * y[k];
      }
      y[i] = sum / _l[i][i];
    }
    final x = List<double>.filled(n, 0);
    for (var i = n - 1; i >= 0; i--) {
      var sum = y[i];
      for (var k = i + 1; k < n; k++) {
        sum -= _l[k][i] * x[k];
      }
      x[i] = sum / _l[i][i];
    }
    return x;
  }
}

double dot(Vector a, Vector b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}

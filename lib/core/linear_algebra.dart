/// The little linear algebra the models need: symmetric positive definite
/// matrices, factored by Cholesky (A = L Lᵀ) to solve systems and to get
/// log-determinants, which Bayesian evidence needs.
///
/// Matrices are lists of rows. Sizes here are small (a few hundred at most),
/// so plain loops are fast enough and easy to check.
library;

import 'dart:math' as math;
import 'dart:typed_data';

typedef Matrix = List<List<double>>;
typedef Vector = List<double>;

/// Rows are [Float64List]s: unboxed, several times faster than a
/// `List<double>` in the loops below.
Matrix zeros(int n, [int? m]) => [for (var i = 0; i < n; i++) Float64List(m ?? n)];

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
  Vector solve(Vector b) => solveUpper(solveLower(b));

  /// y with L y = b.
  Vector solveLower(Vector b) {
    final n = _l.length;
    final y = Float64List(n);
    for (var i = 0; i < n; i++) {
      var sum = b[i];
      for (var k = 0; k < i; k++) {
        sum -= _l[i][k] * y[k];
      }
      y[i] = sum / _l[i][i];
    }
    return y;
  }

  /// x with Lᵀ x = y. If y has independent standard normal entries, x is a
  /// draw from N(0, A⁻¹), which is how posterior samples are made.
  Vector solveUpper(Vector y) {
    final n = _l.length;
    final x = Float64List(n);
    for (var i = n - 1; i >= 0; i--) {
      var sum = y[i];
      for (var k = i + 1; k < n; k++) {
        sum -= _l[k][i] * x[k];
      }
      x[i] = sum / _l[i][i];
    }
    return x;
  }

  /// xᵀ A⁻¹ x, as |L⁻¹ x|²: a prediction's variance under a posterior with
  /// precision A.
  double inverseQuadratic(Vector x) {
    final y = solveLower(x);
    return dot(y, y);
  }
}

double dot(Vector a, Vector b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}

/// The eigenvalues and eigenvectors of a symmetric matrix, largest first:
/// A = V diag(values) Vᵀ, with the eigenvectors as the columns of V, here
/// given as rows ([vectors][k] is the k-th eigenvector).
///
/// Householder reduction to tridiagonal form, then the QL algorithm with
/// implicit shifts (tred2 and tql2, as in EISPACK and JAMA). O(n³), a fraction
/// of a second for the 384 × 384 covariance PCA needs.
({Vector values, Matrix vectors}) symmetricEigen(Matrix a) {
  final n = a.length;
  final v = [for (final row in a) Float64List.fromList(row)];
  final d = Float64List(n);
  final e = Float64List(n);
  _tridiagonalize(v, d, e);
  _diagonalize(v, d, e);
  final order = List<int>.generate(n, (i) => i)..sort((i, j) => d[j].compareTo(d[i]));
  return (
    values: [for (final k in order) d[k]],
    vectors: [
      for (final k in order) [for (var i = 0; i < n; i++) v[i][k]],
    ],
  );
}

/// tred2: leaves the tridiagonal matrix in [d] (diagonal) and [e]
/// (subdiagonal, e[0] unused) and the orthogonal transform in [v].
void _tridiagonalize(Matrix v, Vector d, Vector e) {
  final n = v.length;
  for (var j = 0; j < n; j++) {
    d[j] = v[n - 1][j];
  }
  for (var i = n - 1; i > 0; i--) {
    var scale = 0.0;
    var h = 0.0;
    for (var k = 0; k < i; k++) {
      scale += d[k].abs();
    }
    if (scale == 0) {
      e[i] = d[i - 1];
      for (var j = 0; j < i; j++) {
        d[j] = v[i - 1][j];
        v[i][j] = 0;
        v[j][i] = 0;
      }
    } else {
      for (var k = 0; k < i; k++) {
        d[k] /= scale;
        h += d[k] * d[k];
      }
      var f = d[i - 1];
      var g = math.sqrt(h);
      if (f > 0) g = -g;
      e[i] = scale * g;
      h -= f * g;
      d[i - 1] = f - g;
      for (var j = 0; j < i; j++) {
        e[j] = 0;
      }
      for (var j = 0; j < i; j++) {
        f = d[j];
        v[j][i] = f;
        g = e[j] + v[j][j] * f;
        for (var k = j + 1; k <= i - 1; k++) {
          g += v[k][j] * d[k];
          e[k] += v[k][j] * f;
        }
        e[j] = g;
      }
      f = 0;
      for (var j = 0; j < i; j++) {
        e[j] /= h;
        f += e[j] * d[j];
      }
      final hh = f / (h + h);
      for (var j = 0; j < i; j++) {
        e[j] -= hh * d[j];
      }
      for (var j = 0; j < i; j++) {
        f = d[j];
        g = e[j];
        for (var k = j; k <= i - 1; k++) {
          v[k][j] -= f * e[k] + g * d[k];
        }
        d[j] = v[i - 1][j];
        v[i][j] = 0;
      }
    }
    d[i] = h;
  }
  for (var i = 0; i < n - 1; i++) {
    v[n - 1][i] = v[i][i];
    v[i][i] = 1;
    final h = d[i + 1];
    if (h != 0) {
      for (var k = 0; k <= i; k++) {
        d[k] = v[k][i + 1] / h;
      }
      for (var j = 0; j <= i; j++) {
        var g = 0.0;
        for (var k = 0; k <= i; k++) {
          g += v[k][i + 1] * v[k][j];
        }
        for (var k = 0; k <= i; k++) {
          v[k][j] -= g * d[k];
        }
      }
    }
    for (var k = 0; k <= i; k++) {
      v[k][i + 1] = 0;
    }
  }
  for (var j = 0; j < n; j++) {
    d[j] = v[n - 1][j];
    v[n - 1][j] = 0;
  }
  v[n - 1][n - 1] = 1;
  e[0] = 0;
}

/// tql2: diagonalizes the tridiagonal matrix from [_tridiagonalize], leaving
/// the eigenvalues in [d] and accumulating the eigenvectors into [v].
void _diagonalize(Matrix v, Vector d, Vector e) {
  final n = v.length;
  for (var i = 1; i < n; i++) {
    e[i - 1] = e[i];
  }
  e[n - 1] = 0;
  var f = 0.0;
  var tst1 = 0.0;
  const eps = 2.220446049250313e-16;
  for (var l = 0; l < n; l++) {
    tst1 = math.max(tst1, d[l].abs() + e[l].abs());
    var m = l;
    while (m < n) {
      if (e[m].abs() <= eps * tst1) break;
      m++;
    }
    if (m > l) {
      do {
        var g = d[l];
        var p = (d[l + 1] - g) / (2 * e[l]);
        var r = _hypot(p, 1);
        if (p < 0) r = -r;
        d[l] = e[l] / (p + r);
        d[l + 1] = e[l] * (p + r);
        final dl1 = d[l + 1];
        var h = g - d[l];
        for (var i = l + 2; i < n; i++) {
          d[i] -= h;
        }
        f += h;
        p = d[m];
        var c = 1.0, c2 = 1.0, c3 = 1.0;
        final el1 = e[l + 1];
        var s = 0.0, s2 = 0.0;
        for (var i = m - 1; i >= l; i--) {
          c3 = c2;
          c2 = c;
          s2 = s;
          g = c * e[i];
          h = c * p;
          r = _hypot(p, e[i]);
          e[i + 1] = s * r;
          s = e[i] / r;
          c = p / r;
          p = c * d[i] - s * g;
          d[i + 1] = h + s * (c * g + s * d[i]);
          for (var k = 0; k < n; k++) {
            h = v[k][i + 1];
            v[k][i + 1] = s * v[k][i] + c * h;
            v[k][i] = c * v[k][i] - s * h;
          }
        }
        p = -s * s2 * c3 * el1 * e[l] / dl1;
        e[l] = s * p;
        d[l] = c * p;
      } while (e[l].abs() > eps * tst1);
    }
    d[l] += f;
    e[l] = 0;
  }
}

double _hypot(double a, double b) => math.sqrt(a * a + b * b);

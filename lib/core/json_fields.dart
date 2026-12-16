/// Reading a settings object out of hand-editable JSON, value by value: one
/// that is missing, of the wrong kind, or not among the choices keeps its
/// default, so an older or hand-edited file never stops Larder from starting.
library;

class JsonFields {
  JsonFields(Object? json) : _json = json is Map<String, Object?> ? json : const {};

  final Map<String, Object?> _json;

  /// The value at [key] if it is a [T] that [allowed] accepts.
  T pick<T>(String key, T fallback, [bool Function(T)? allowed]) => switch (_json[key]) {
    final T value when allowed?.call(value) ?? true => value,
    _ => fallback,
  };

  /// A number among [choices]; JSON does not tell 2 from 2.0.
  double number(String key, double fallback, List<double> choices) => switch (_json[key]) {
    final num value when choices.contains(value.toDouble()) => value.toDouble(),
    _ => fallback,
  };

  /// One of an enum's [values], saved by its name.
  E choice<E extends Enum>(String key, List<E> values, E fallback) => switch (_json[key]) {
    final String name => values.asNameMap()[name] ?? fallback,
    _ => fallback,
  };

  /// The object at [key], to read with its own fields.
  Object? section(String key) => _json[key];
}

/// Isolates that embed posts in the background (PLAN.md §5), each holding its
/// own copy of the model so that it is loaded once, not once per post. They
/// also embed what you search for, ahead of any posts waiting.
///
/// Two by default: embedding is the heaviest work Larder does, and two leaves
/// the rest of the machine's cores for the interface and everything else.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:isolate';
import 'dart:typed_data';

import 'meaning.dart';

class EmbeddingWorkers {
  EmbeddingWorkers._(this.modelName, this._workers);

  /// Starts [count] workers, each loading the model in [folder]. Throws if the
  /// model cannot be loaded.
  static Future<EmbeddingWorkers> start(String folder, {int count = 2}) async {
    final workers = <_Worker>[];
    try {
      for (var i = 0; i < count; i++) {
        workers.add(await _Worker.start(folder));
      }
    } catch (_) {
      for (final worker in workers) {
        worker.kill();
      }
      rethrow;
    }
    return EmbeddingWorkers._(workers.first.modelName, workers);
  }

  /// The name stored with every vector these workers make.
  final String modelName;
  final List<_Worker> _workers;
  final _waiting = Queue<_Job>();
  bool _closed = false;

  /// The vectors of a post, worked out by the next free worker.
  Future<PostVectors> embed(String title, String html) async =>
      await _ask(_Job((title, html)), first: false) as PostVectors;

  /// The vector of a search, from the next free worker: it goes ahead of
  /// posts waiting, since someone is waiting on it.
  Future<Float32List> embedQuery(String query) async =>
      await _ask(_Job(query), first: true) as Float32List;

  Future<Object> _ask(_Job job, {required bool first}) {
    if (_closed) return Future.error(const WorkersStopped('the workers are closed'));
    first ? _waiting.addFirst(job) : _waiting.add(job);
    _dispatch();
    return job.done.future;
  }

  void _dispatch() {
    if (_workers.every((worker) => worker.stopped)) {
      _failWaiting('every embedding worker has stopped');
      return;
    }
    for (final worker in _workers) {
      if (_waiting.isEmpty) return;
      if (worker.busy || worker.stopped) continue;
      final job = _waiting.removeFirst();
      worker.run(job).whenComplete(_dispatch);
    }
  }

  /// Stops the workers. Posts still waiting fail with [WorkersStopped].
  void close() {
    _closed = true;
    for (final worker in _workers) {
      worker.kill();
    }
    _failWaiting('the workers are closed');
  }

  void _failWaiting(String why) {
    for (final job in _waiting) {
      job.done.completeError(WorkersStopped(why));
    }
    _waiting.clear();
  }
}

/// One post could not be embedded: the model failed on its text. Trying
/// again would fail the same way.
class EmbeddingFailed implements Exception {
  const EmbeddingFailed(this.message);
  final String message;
  @override
  String toString() => 'could not embed: $message';
}

/// The workers stopped (closed, or an isolate died): nothing says the post
/// itself is at fault.
class WorkersStopped implements Exception {
  const WorkersStopped(this.message);
  final String message;
  @override
  String toString() => message;
}

class _Job {
  _Job(this.request);

  /// A post's (title, html), or the text of a search.
  final Object request;

  /// [PostVectors] for a post, a [Float32List] for a search.
  final done = Completer<Object>();
}

/// One isolate and the ports to talk to it. It does one job at a time.
class _Worker {
  _Worker._(this._isolate, this._requests, this._port, Stream<Object?> replies, this.modelName) {
    replies.listen(_onReply);
  }

  static Future<_Worker> start(String folder) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(
      _serve,
      (folder, port.sendPort),
      onError: port.sendPort,
      onExit: port.sendPort,
      debugName: 'embedding',
    );
    final replies = port.asBroadcastStream();
    final first = await replies.first;
    if (first case (final SendPort requests, final String modelName)) {
      return _Worker._(isolate, requests, port, replies, modelName);
    }
    isolate.kill();
    port.close();
    throw StateError('the embedding model did not load: $first');
  }

  final Isolate _isolate;
  final SendPort _requests;
  final ReceivePort _port;
  final String modelName;
  _Job? _current;

  /// Whether the isolate has stopped, by an error it did not catch.
  bool get stopped => _stopped;
  bool _stopped = false;

  bool get busy => _current != null;

  Future<void> run(_Job job) {
    _current = job;
    _requests.send(job.request);
    return job.done.future.then((_) {}, onError: (_) {});
  }

  void _onReply(Object? message) {
    final job = _current;
    _current = null;
    switch (message) {
      case (final Float32List title, final Float32List? body):
        job?.done.complete(PostVectors(title: title, body: body));
      case final Float32List query:
        job?.done.complete(query);
      case final String error:
        job?.done.completeError(EmbeddingFailed(error));
      default:
        // An uncaught error ([error, stack]) or the isolate exiting (null).
        _stopped = true;
        _port.close();
        job?.done.completeError(WorkersStopped('the embedding worker stopped: $message'));
    }
  }

  void kill() {
    _stopped = true;
    _isolate.kill(priority: Isolate.immediate);
    _port.close();
    final job = _current;
    _current = null;
    if (job != null && !job.done.isCompleted) {
      job.done.completeError(const WorkersStopped('the workers are closed'));
    }
  }
}

/// The worker's side: load the model, say which it is, then embed each post
/// or search sent until killed. One that fails is answered with the error's
/// text.
void _serve((String, SendPort) start) {
  final (folder, replies) = start;
  final Embedder embedder;
  try {
    embedder = Embedder.load(folder);
  } catch (error) {
    replies.send('$error');
    return;
  }
  final requests = ReceivePort();
  replies.send((requests.sendPort, embedder.name));
  requests.listen((message) {
    try {
      switch (message) {
        case (final String title, final String html):
          final vectors = embedder.embedPost(title, html);
          replies.send((vectors.title, vectors.body));
        case final String query:
          replies.send(embedder.embedQuery(query));
      }
    } catch (error) {
      replies.send('$error');
    }
  });
}

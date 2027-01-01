import 'dart:collection';

import 'package:flutter_tts/flutter_tts.dart';

import '../domain/alert_engine.dart';

/// File de lecture vocale hors ligne. Les alertes de sécurité passent devant
/// et ignorent le mode silence.
class VoiceService {
  final FlutterTts _tts = FlutterTts();
  final Queue<RoadAlert> _queue = Queue();
  bool _draining = false;
  DateTime? _mutedUntil;
  String? lastSpoken;

  Future<void> init() async {
    await _tts.setLanguage('fr-FR');
    await _tts.setSpeechRate(0.5);
    await _tts.setVolume(1.0);
    await _tts.awaitSpeakCompletion(true);
  }

  /// Voix française installée sur le téléphone ?
  Future<bool> frenchAvailable() async {
    try {
      return await _tts.isLanguageAvailable('fr-FR') == true;
    } catch (_) {
      return false;
    }
  }

  bool get isMuted {
    final until = _mutedUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void muteFor(Duration d) => _mutedUntil = DateTime.now().add(d);
  void unmute() => _mutedUntil = null;

  void say(RoadAlert alert) {
    if (alert.priority != AlertPriority.safety && isMuted) return;
    if (alert.priority == AlertPriority.safety) {
      _queue.addFirst(alert);
    } else {
      _queue.addLast(alert);
    }
    _drain();
  }

  void sayText(String text, {bool safety = false}) => say(RoadAlert(
        key: 'text',
        text: text,
        priority: safety ? AlertPriority.safety : AlertPriority.normal,
      ));

  void repeatLast() {
    final last = lastSpoken;
    if (last != null) sayText(last, safety: true);
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty) {
        final a = _queue.removeFirst();
        lastSpoken = a.text;
        await _tts.speak(a.text);
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> stop() async {
    _queue.clear();
    await _tts.stop();
  }
}

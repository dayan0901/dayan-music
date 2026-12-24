// Uses Dayan on a simulated iPhone and writes down what happened. Started by
// .github/workflows/iphone.yml; never part of the app itself.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' as app;
import 'package:musify/screens/now_playing_page.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/router_service.dart';
import 'package:path_provider/path_provider.dart';

late final File _report;

void note(String text) {
  _report.writeAsStringSync(
    '${DateTime.now().toIso8601String().substring(11, 19)} $text\n',
    mode: FileMode.append,
    flush: true,
  );
}

Future<void> wait(num seconds) =>
    Future<void>.delayed(Duration(milliseconds: (seconds * 1000).round()));

Future<void> step(String name, Future<Object?> Function() action) async {
  try {
    final result = await action().timeout(const Duration(seconds: 45));
    note('$name: $result');
  } catch (e) {
    note('$name FAILED: $e');
  }
}

/// Asks for a picture of the screen and waits until it was taken.
Future<void> picture(String name) async {
  final request = File('${_report.parent.path}/picture')
    ..writeAsStringSync(name, flush: true);
  for (var i = 0; i < 60 && request.existsSync(); i++) {
    await wait(0.25);
  }
}

int _pointer = 100;

/// Touches the screen where [text] stands, as a finger would.
Future<bool> tapText(String text) async {
  Rect? place;
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Text && widget.data == text) {
      final box = element.renderObject;
      if (box is RenderBox && box.hasSize && box.attached) {
        place = box.localToGlobal(Offset.zero) & box.size;
      }
    }
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
  if (place == null) return false;
  final pointer = _pointer++;
  final position = place!.center;
  GestureBinding.instance.handlePointerEvent(
    PointerDownEvent(pointer: pointer, position: position),
  );
  await wait(0.08);
  GestureBinding.instance.handlePointerEvent(
    PointerUpEvent(pointer: pointer, position: position),
  );
  await wait(1.2);
  return true;
}

String _playing() {
  final player = app.audioHandler.audioPlayer;
  return 'playing=${player.playing} ${player.processingState.name} '
      'at ${player.position.inMilliseconds} of '
      '${player.duration?.inMilliseconds} ms';
}

Future<void> _checkTone() async {
  const address = 'http://127.0.0.1:9000/tone.m4a';
  final player = app.audioHandler.audioPlayer;
  await step('tone, as Apple measures it', () async {
    final other = AudioPlayer();
    final length = await other.setUrl(address);
    await other.dispose();
    return length;
  });
  await step('tone, as Dayan plays it', () async {
    final source = await app.audioHandler.buildAudioSource(
      {'ytid': 'tone', 'title': 'Tone', 'artist': 'Check'},
      '$address?dur=40.0',
      false,
    );
    final length = await player.setAudioSource(source!);
    unawaited(player.play());
    await wait(3);
    final early = _playing();
    await player.seek(const Duration(seconds: 37));
    await wait(5);
    return '$length, then $early, at the end ${_playing()}';
  });
  await player.stop();
}

Future<void> _checkSongs() async {
  for (final id in ['YQHsXMglC9A', 'JGwWNGJdvx8', 'fJ9rUzIMcZQ']) {
    await step('address of $id', () async {
      final url = await fetchSongStreamUrl(id, false);
      if (url == null) return 'none (refused: $lastStreamRefused)';
      final uri = Uri.parse(url);
      final other = AudioPlayer();
      final length = await other.setUrl(url);
      await other.dispose();
      return '${uri.queryParameters['itag']} dur=${uri.queryParameters['dur']}'
          ' Apple says $length';
    });
  }
  await step('play a song', () async {
    final watch = Stopwatch()..start();
    unawaited(
      app.audioHandler.playSong({
        'ytid': 'YQHsXMglC9A',
        'title': 'Hello',
        'artist': 'Adele',
        'image': '',
        'lowResImage': '',
        'highResImage': '',
      }),
    );
    while (app.audioHandler.audioPlayer.position < const Duration(seconds: 1) &&
        watch.elapsed < const Duration(seconds: 30)) {
      await wait(0.1);
    }
    return 'heard after ${watch.elapsedMilliseconds - 1000} ms, ${_playing()}';
  });
}

Future<void> _checkPhone() async {
  await step('unmetered network', NativeBridge.isUnmeteredNetwork);
  await step(
    'speaking',
    () => NativeBridge.speak('Playing Hello', languageTag: 'en-IN'),
  );
  await step('smaller photo', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.green, BlendMode.src);
    final image = await recorder.endRecording().toImage(3000, 2000);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final photo = await NativeBridge.shrinkPhoto(png!.buffer.asUint8List());
    return '${photo?.width}x${photo?.height}, ${photo?.bytes.length} bytes';
  });
  await step('voice message', () async {
    if (!await NativeBridge.startRecording()) return 'not allowed';
    await wait(2);
    final voice = await NativeBridge.stopRecording();
    if (voice == null) return 'nothing recorded';
    return '${voice.length}, ${File(voice.path).lengthSync()} bytes';
  });
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _report = File(
    '${(await getApplicationDocumentsDirectory()).path}/report.txt',
  );
  final showError = FlutterError.onError;
  FlutterError.onError = (details) {
    note('ERROR ${details.exceptionAsString().split('\n').take(3).join(' ')}');
    showError?.call(details);
  };
  app.main();
  await wait(12);
  note('started, folder $applicationDirPath');
  await picture('1-welcome');
  await step('skip the welcome', () => tapText('Skip'));
  await wait(3);
  await picture('2-home');
  await _checkPhone();
  await _checkTone();
  await _checkSongs();
  await step('open the player', () async {
    unawaited(openPlayer(NavigationManager().context));
    await wait(5);
    return _playing();
  });
  await picture('3-player');
  await step('close the player', () async {
    Navigator.of(NavigationManager().context, rootNavigator: true).pop();
    await wait(1);
    return _playing();
  });
  for (final (index, page) in const [
    '/search',
    '/library',
    '/settings',
    '/settings/appearance',
  ].indexed) {
    await step('open $page', () async {
      NavigationManager.router.go(page);
      await wait(3);
      return 'ok';
    });
    await picture('${index + 4}${page.replaceAll('/', '-')}');
  }
  note('FINISHED');
}

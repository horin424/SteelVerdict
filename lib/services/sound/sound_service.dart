import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

class SoundService {
  // Without the position, which nothing here shows: a player asks the phone for it
  // on every frame, and once more per frame for each time it is told to go on.
  final AudioPlayer _bgmPlayer = AudioPlayer()..positionUpdater = null;
  final AudioPlayer _sfxPlayer = AudioPlayer()..positionUpdater = null;

  bool _enabled = true;

  /// The app is out of sight: another app is in front or the screen is off. On an
  /// iPhone also while an ad covers it.
  bool _away = false;

  /// A full-screen ad is open. It has a sound of its own.
  bool _adOpen = false;

  /// The music that was asked for last.
  String? _currentBgm;

  /// The music the player holds; null while it changes.
  String? _loadedBgm;

  double _bgmVolume = 0.35;
  double _sfxVolume = 0.7;

  double get bgmVolume => _bgmVolume;
  double get sfxVolume => _sfxVolume;

  Future<void> init(bool enabled, {double? bgmVolume, double? sfxVolume}) async {
    _enabled = enabled;
    if (bgmVolume != null) _bgmVolume = bgmVolume;
    if (sfxVolume != null) _sfxVolume = sfxVolume;
    await _respectSilentMode(); // first, before any sound can start
    await _bgmPlayer.setVolume(enabled ? _bgmVolume : 0.0);
    await _sfxPlayer.setVolume(enabled ? _sfxVolume : 0.0);
    await _bgmPlayer.setReleaseMode(ReleaseMode.loop);
  }

  /// iPhone only. The player plugin's own setting (playback) plays on when the
  /// phone is switched to silent. soloAmbient, the default of iOS itself, is
  /// quiet then. On Android the media volume decides, so nothing is set there.
  Future<void> _respectSilentMode() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(category: AVAudioSessionCategory.soloAmbient),
        ),
      );
    } catch (e) {
      debugPrint('SoundService.respectSilentMode error: $e');
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _enabled = enabled;
    await _bgmPlayer.setVolume(enabled ? _bgmVolume : 0.0);
    await _sfxPlayer.setVolume(enabled ? _sfxVolume : 0.0);
    await _playOrPauseBgm();
  }

  /// Android plays on when the app is left. An iPhone stops the music by itself,
  /// but doesn't start it again: that is up to the app ([returnToApp]).
  Future<void> leaveApp() async {
    _away = true;
    await _playOrPauseBgm();
    await stopSfx();
  }

  /// The app is in front again. On an iPhone this counts even if it was never out
  /// of sight: the phone stops the music for a call and leaves it stopped. Android
  /// starts it again by itself. If it doesn't, the player chose other music.
  Future<void> returnToApp() async {
    if (!_away && defaultTargetPlatform != TargetPlatform.iOS) return;
    _away = false;
    await _playOrPauseBgm();
  }

  /// An ad takes the phone's sound for itself. Android then stops the music for
  /// good, and the end of the ad isn't a return to the app there ([returnToApp]):
  /// its screen is see-through. Google asks for silence before the ad is heard.
  Future<void> adOpened() async {
    _adOpen = true;
    await _playOrPauseBgm();
    await stopSfx();
  }

  Future<void> adClosed() async {
    _adOpen = false;
    await _playOrPauseBgm();
  }

  Future<void> setBgmVolume(double volume) async {
    _bgmVolume = volume.clamp(0.0, 1.0);
    if (_enabled) {
      await _bgmPlayer.setVolume(_bgmVolume);
    }
  }

  Future<void> setSfxVolume(double volume) async {
    _sfxVolume = volume.clamp(0.0, 1.0);
    if (_enabled) {
      await _sfxPlayer.setVolume(_sfxVolume);
    }
  }

  // BGM -----------------------------------------------------------------------

  Future<void> playBgm(String filename) async {
    try {
      if (_currentBgm == filename) return;
      _currentBgm = filename;
      await _bgmPlayer.stop();
      await _bgmPlayer.setReleaseMode(ReleaseMode.loop);
      await _bgmPlayer.setVolume(_enabled ? _bgmVolume : 0.0);
      // The first load takes a moment. If other music (or none) was asked for
      // meanwhile, like in and out of a battle, this one must not start any more.
      await _bgmPlayer.audioCache.load('audio/$filename');
      if (_currentBgm != filename) return;
      _loadedBgm = null;
      await _bgmPlayer.setSource(AssetSource('audio/$filename'));
      if (_currentBgm != filename) return;
      _loadedBgm = filename;
      await _playOrPauseBgm();
    } catch (e) {
      debugPrint('SoundService.playBgm error: $e');
    }
  }

  /// Music plays while the app is in sight, no ad is open and its sound is
  /// switched on. A player that runs without a sound would still stop the music
  /// of other apps. While new music loads there is nothing to do: playBgm comes
  /// here afterwards.
  Future<void> _playOrPauseBgm() async {
    if (_currentBgm == null || _currentBgm != _loadedBgm) return;
    try {
      if (_enabled && !_away && !_adOpen) {
        await _bgmPlayer.resume();
      } else {
        await _bgmPlayer.pause();
      }
    } catch (e) {
      debugPrint('SoundService.playOrPauseBgm error: $e');
    }
  }

  Future<void> stopBgm() async {
    try {
      _currentBgm = null;
      await _bgmPlayer.stop();
    } catch (e) {
      debugPrint('SoundService.stopBgm error: $e');
    }
  }

  // SFX -----------------------------------------------------------------------

  Future<void> playSfx(String filename) async {
    if (!_enabled) return;
    try {
      await _sfxPlayer.stop();
      await _sfxPlayer.setVolume(_sfxVolume);
      if (_away || _adOpen) return;
      await _sfxPlayer.play(AssetSource('audio/$filename'));
    } catch (e) {
      debugPrint('SoundService.playSfx error: $e');
    }
  }

  /// Ends the effect that is still playing, like the long victory sound.
  Future<void> stopSfx() async {
    try {
      await _sfxPlayer.stop();
    } catch (e) {
      debugPrint('SoundService.stopSfx error: $e');
    }
  }

  Future<void> playVictory() => playSfx('sfx_victory.wav');
  Future<void> playDefeat()  => playSfx('sfx_defeat.mp3');
  Future<void> playButton()  => playSfx('sfx_button.wav');

  void dispose() {
    _bgmPlayer.dispose();
    _sfxPlayer.dispose();
  }
}

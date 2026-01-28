import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'dart:async';

class SoundService {
  static final AudioPlayer _player = AudioPlayer();
  static String? _currentSource;

  // Simple Beep/Alert URL
  static const String _alertSoundUrl = "https://actions.google.com/sounds/v1/alarms/digital_watch_alarm_long.ogg"; 
  static const String _sosSoundUrl = "https://actions.google.com/sounds/v1/emergency/emergency_siren_short_burst.ogg"; 

  // 🔹 SOS: Siren Loop
  static Future<void> playSOSLoop() async {
    try {
      if (_player.state == PlayerState.playing && 
          _player.releaseMode == ReleaseMode.loop &&
          _currentSource == _sosSoundUrl) {
          return;
      }
      
      print("SoundService: Starting SOS Loop");
      await _player.stop();
      _currentSource = _sosSoundUrl;
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.play(UrlSource(_sosSoundUrl));
      
      HapticFeedback.heavyImpact();
    } catch (e) {
      print("SoundService: Error playing SOS loop: $e");
      SystemSound.play(SystemSoundType.alert);
    }
  }

  // 🔹 SOS: Play exactly X times
  static Future<void> playSOSXTimes(int times) async {
    try {
      print("SoundService: Playing SOS $times times");
      await _player.stop();
      _currentSource = null; // Clear to allow transition back to loop if needed
      await _player.setReleaseMode(ReleaseMode.stop);
      
      int count = 0;
      StreamSubscription? sub;
      
      sub = _player.onPlayerComplete.listen((_) async {
        count++;
        if (count < times) {
           print("SoundService: Play #$count complete, playing next...");
           await _player.play(UrlSource(_sosSoundUrl));
        } else {
           print("SoundService: Finished playing $times times");
           sub?.cancel();
        }
      });

      await _player.play(UrlSource(_sosSoundUrl));
    } catch (e) {
      print("SoundService: Error playing SOS X times: $e");
    }
  }

  // 🔹 QUEUE: Gentle Loop
  static Future<void> playQueueLoop() async {
     try {
       if (_player.state == PlayerState.playing && 
           _player.releaseMode == ReleaseMode.loop &&
           _currentSource == _alertSoundUrl) {
           return;
       }
       
       print("SoundService: Starting Queue Loop");
       await _player.stop();
       _currentSource = _alertSoundUrl;
       await _player.setReleaseMode(ReleaseMode.loop);
       await _player.play(UrlSource(_alertSoundUrl));
     } catch (e) {
       print("SoundService: Error playing Queue loop: $e");
     }
  }

  static Future<void> stopLoop() async {
    try {
      if (_player.state == PlayerState.stopped) return;
      print("SoundService: Stopping all sounds");
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.stop); 
      _currentSource = null;
    } catch (e) {
      print("SoundService: Error stopping sound: $e");
    }
  }

  // Single alert
  static Future<void> playGeneralAlert() async {
    try {
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.stop); 
      await _player.play(UrlSource(_alertSoundUrl));
      HapticFeedback.mediumImpact();
    } catch (e) {
      print("SoundService: Error playing alert sound: $e");
    }
  }

  static Future<void> vibrate() async {
    await HapticFeedback.vibrate();
  }
}

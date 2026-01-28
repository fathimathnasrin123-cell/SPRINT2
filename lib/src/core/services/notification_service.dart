
import 'dart:async';
import 'dart:typed_data'; // Added for Int32List
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
// Local User model
import '../../../models/notification_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'; // Added
import 'package:shared_preferences/shared_preferences.dart';
import '../../../main.dart'; // Access navigatorKey
import '../../features/appointments/screens/live_queue_screen.dart'; // Navigation target
import 'sound_service.dart'; // Added to stop sound

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Channel for high importance notifications (Sound & Vibration)
  final AndroidNotificationChannel _channel = const AndroidNotificationChannel(
    'high_importance_channel', // id
    'High Importance Notifications', // title
    description: 'This channel is used for important notifications.',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  bool _isInitialized = false;
  // Preferences
  bool _userEnabledNotifications = true;
  bool _enableSound = true;
  bool _enableVibrate = true;
  int _tokenAlertThreshold = 5;
  bool _enableAppointmentReminders = true;
  bool _enableMedicineReminders = true;

  bool get areNotificationsEnabled => _userEnabledNotifications;

  Future<void> initialize() async {
    if (_isInitialized) return;

    // 1. Check Preferences
    final prefs = await SharedPreferences.getInstance();
    _userEnabledNotifications = prefs.getBool('enable_notifications') ?? true;
    _enableSound = prefs.getBool('enable_sound') ?? true;
    _enableVibrate = prefs.getBool('enable_vibrate') ?? true;
    _tokenAlertThreshold = prefs.getInt('token_alert_threshold') ?? 5;
    _enableAppointmentReminders = prefs.getBool('enable_appointment_reminders') ?? true;
    _enableMedicineReminders = prefs.getBool('enable_medicine_reminders') ?? true;

    if (!_userEnabledNotifications) {
      if (kDebugMode) print("Notifications disabled by user preference.");
      _isInitialized = true; 
      return;
    }

    // 2. Request Permission (Only if enabled)
    try {
      NotificationSettings settings = await _firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      if (kDebugMode) {
        print('User granted permission: ${settings.authorizationStatus}');
      }
    } catch (e) {
      if (kDebugMode) print("Error requesting permission: $e");
    }

    // 3. Setup Local Notifications
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings();

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
    );

    await _flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) async {
        // Handle notification tap
        if (response.payload == 'live_queue') {
           SoundService.stopLoop(); // Stop alarm
           navigatorKey.currentState?.push(
             MaterialPageRoute(builder: (_) => const LiveQueueScreen(isStaff: false)),
           );
        }
      },
    );

    // Create the channel
    await _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    // 4. Handle Foreground Messages (FCM)
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (!_userEnabledNotifications) return;

      RemoteNotification? notification = message.notification;
      AndroidNotification? android = message.notification?.android;
      Map<String, dynamic> data = message.data;

      // Check specific types settings
      String type = data['type'] ?? 'general';
      if (type == 'appointment_reminder' && !_enableAppointmentReminders) return;
      if (type == 'medicine_reminder' && !_enableMedicineReminders) return;


      if (notification != null && android != null) {
        showLocalNotification(
          title: notification.title ?? 'New Notification',
          body: notification.body ?? '',
          priority: data['priority'] ?? 'medium', // Get priority from data payload
        );
      }
    });

    // 5. Get Token & Save
    try {
      String? token = await _firebaseMessaging.getToken();
      if (token != null) {
          await _saveDeviceToken(token);
      }
      _firebaseMessaging.onTokenRefresh.listen(_saveDeviceToken);
    } catch (e) {
       if (kDebugMode) print("Error getting token: $e");
    }

    _isInitialized = true;
  }

  // --- Setting Getters & Setters ---
  
  // ignore: unnecessary_getters_setters
  bool get enableSound => _enableSound;
  bool get enableVibrate => _enableVibrate;
  int get tokenAlertThreshold => _tokenAlertThreshold;
  bool get enableAppointmentReminders => _enableAppointmentReminders;
  bool get enableMedicineReminders => _enableMedicineReminders;

  Future<void> updateSettings({
    bool? enableNotifications,
    bool? enableSound,
    bool? enableVibrate,
    int? tokenAlertThreshold,
    bool? enableAppointmentReminders,
    bool? enableMedicineReminders,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    
    if (enableNotifications != null) {
      _userEnabledNotifications = enableNotifications;
      await prefs.setBool('enable_notifications', enableNotifications);
      if (enableNotifications) {
          _isInitialized = false; 
          await initialize();
      }
    }
    if (enableSound != null) {
      _enableSound = enableSound;
      await prefs.setBool('enable_sound', enableSound);
    }
    if (enableVibrate != null) {
      _enableVibrate = enableVibrate;
      await prefs.setBool('enable_vibrate', enableVibrate);
    }
    if (tokenAlertThreshold != null) {
      _tokenAlertThreshold = tokenAlertThreshold;
      await prefs.setInt('token_alert_threshold', tokenAlertThreshold);
    }
    if (enableAppointmentReminders != null) {
      _enableAppointmentReminders = enableAppointmentReminders;
      await prefs.setBool('enable_appointment_reminders', enableAppointmentReminders);
    }
    if (enableMedicineReminders != null) {
      _enableMedicineReminders = enableMedicineReminders;
      await prefs.setBool('enable_medicine_reminders', enableMedicineReminders);
    }

    // Sync to Firestore for Backend Cloud Functions to respect
    auth.User? user = auth.FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        await _firestore.collection('users').doc(user.uid).set({
           if (enableNotifications != null) 'enable_notifications': enableNotifications,
           if (enableSound != null) 'enable_sound': enableSound, // Used by client, but good to store
           if (enableVibrate != null) 'enable_vibrate': enableVibrate,
           if (tokenAlertThreshold != null) 'token_alert_threshold': tokenAlertThreshold,
           if (enableAppointmentReminders != null) 'enable_appointment_reminders': enableAppointmentReminders,
           if (enableMedicineReminders != null) 'enable_medicine_reminders': enableMedicineReminders,
        }, SetOptions(merge: true));
      } catch (e) {
        if (kDebugMode) print("Error syncing settings to Firestore: $e");
      }
    }
  }


  Future<void> _saveDeviceToken(String token) async {
    auth.User? user = auth.FirebaseAuth.instance.currentUser;
    if (user != null) {
      await _firestore.collection('users').doc(user.uid).update({
        'fcmToken': token,
      }).catchError((e) {
        _firestore.collection('users').doc(user.uid).set({
             'fcmToken': token,
        }, SetOptions(merge: true));
      });
    }
  }

  // --- Displaying Notifications ---

  Future<void> showLocalNotification({
    required String title,
    required String body,
    int id = 0,
    String? payload,
    String priority = 'medium',
  }) async {
    if (!_userEnabledNotifications) return; 

    // Determine Importance & Priority based on 'priority' string
    // Critical = Ongoing, High Importance, Sound, Vibrate (if global active)
    
    bool isCritical = priority == 'critical';
    
    // Play sound/vribute only if globally enabled
    bool playSound = _enableSound;
    bool enableVibration = _enableVibrate;

    AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      _channel.id,
      _channel.name,
      channelDescription: _channel.description,
      icon: '@mipmap/ic_launcher',
      importance: isCritical ? Importance.max : Importance.high,
      priority: isCritical ? Priority.max : Priority.high,
      playSound: playSound,
      enableVibration: enableVibration,
      ongoing: isCritical, // Persistent until dismissed by app logic (or user if autoCancel is true, but usually ongoing means user can't swipe away)
      autoCancel: !isCritical, // If critical, tap doesn't dismiss automatically? Or we want it persisting.
      // Typically 'ongoing' means notification stays in status bar. 
      // We want it to "persist reliably until acknowledged". 
      // So ongoing=true.
      fullScreenIntent: isCritical, // Pop up on screen for critical
      category: isCritical ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.status,
      audioAttributesUsage: isCritical ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
    );

    await _flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: playSound,
          interruptionLevel: isCritical ? InterruptionLevel.critical : InterruptionLevel.active,
        ),
      ),
      payload: payload,
    );
  }
  
  // --- Cancel Notification ---
  Future<void> cancelNotification(int id) async {
    await _flutterLocalNotificationsPlugin.cancel(id);
  }

  // --- Queue Monitor ---
  StreamSubscription? _queueSubscription;

  void startQueueMonitoring(String activeTokenDocId, int myTokenNumber) async {
    if (_queueSubscription != null) return;
    
    // Check Language
    final prefs = await SharedPreferences.getInstance();
    final String lang = prefs.getString('language_code') ?? 'en'; 

    _queueSubscription = _firestore
        .collection('live_queue')
        .doc(activeTokenDocId) 
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists) {
        // Safe cast
        var data = snapshot.data();
        int currentToken =  data != null && data.containsKey('currentToken') ? data['currentToken'] : 0;
        
        int diff = myTokenNumber - currentToken;
        
        // Stop if passed
        if (currentToken >= myTokenNumber) {
           stopQueueMonitoring();
           cancelNotification(999);
           return;
        }

        // Use user preference for threshold
        if (diff > 0 && diff <= _tokenAlertThreshold) {
          
          bool isCritical = diff <= 2; // "Up Next" logic default or threshold
          bool isUpNext = diff == 1; // Strict "Up Next" usually means immediate next, but 1 or 2 is safe zone.
          
          String title = lang == 'ml' ? 'നിങ്ങളുടെ ഊഴം അടിക്കുന്നു!' : 'Up Next: Your Turn is Near!';
          String body = lang == 'ml' 
             ? 'നിങ്ങളുടെ ടോക്കൺ: $myTokenNumber. നിലവിലെ ടോക്കൺ: $currentToken. ($diff പേർ കൂടി)'
             : 'Token #$myTokenNumber. Current: $currentToken. ($diff people ahead). Get ready!';
          
          // Specific Android configurations for "Alarm" behavior
          final AndroidNotificationDetails androidPlatformChannelSpecifics = AndroidNotificationDetails(
              'queue_alert_channel', 
              'Queue Alerts',
              channelDescription: 'Alarm notifications for Live Queue',
              importance: Importance.max,
              priority: Priority.max,
              ticker: 'ticker',
              additionalFlags: Int32List.fromList(<int>[4]), // FLAG_INSISTENT (4) for looping sound
              styleInformation: BigTextStyleInformation(body),
              fullScreenIntent: true, // Show immediate
              category: AndroidNotificationCategory.alarm,
              playSound: true,
              enableVibration: true,
          );

          final NotificationDetails platformChannelSpecifics = NotificationDetails(android: androidPlatformChannelSpecifics);

          _flutterLocalNotificationsPlugin.show(
              999, // Fixed ID to update same notification
              title,
              body,
              platformChannelSpecifics,
              payload: 'live_queue'
          );

          // --- KEY CHANGE: Trigger In-App Popup if "Up Next" ---
          // "Up Next" usually implies you are the very next person or currently active in buffer.
          // Requirement: "live queue token status changes to “Up Next,” ... immediately trigger a high-priority alert ... and display a clear “You are next” popup"
          if (isCritical) { 
             _triggerInAppUpNextAlert(myTokenNumber, currentToken, lang);
          }
          
        } else {
          // If we moved out of range (e.g. queue reversed? unlikely) or before threshold
          cancelNotification(999); 
        }
      }
    });
  }

  // Prevents multiple dialogs stacking
  bool _isDialogOpen = false;

  void _triggerInAppUpNextAlert(int myToken, int currentToken, String lang) {
     if (_isDialogOpen) return;
     
     final context = navigatorKey.currentState?.overlay?.context;
     if (context == null) return;

     _isDialogOpen = true;

     // Play Sound Explicitly for In-App experience
     // Using Queue Loop (Alarm) as requested "small alarm sound" that stops on tap
     SoundService.playQueueLoop(); 

     showDialog(
       context: context,
       barrierDismissible: false, // Force interaction
       builder: (context) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Colors.red, width: 2)),
            backgroundColor: Colors.white,
            title: Row(
              children: [
                const Icon(Icons.notifications_active, color: Colors.red, size: 32),
                const SizedBox(width: 12),
                Expanded(child: Text(lang == 'ml' ? 'നിങ്ങളുടെ ഊഴം അടിക്കുന്നു!' : 'YOU ARE NEXT!', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold))),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                 Text(
                   lang == 'ml' 
                   ? 'നിങ്ങളുടെ ടോക്കൺ വേഗത്തിൽ വിളിക്കും. ദയവായി തയ്യാറാകുക.' 
                   : 'Your token is coming up immediately. Please proceed to the room.',
                   style: const TextStyle(fontSize: 18),
                 ),
                 const SizedBox(height: 20),
                 Container(
                   padding: const EdgeInsets.all(12),
                   color: Colors.green.shade50,
                   child: Row(
                     mainAxisAlignment: MainAxisAlignment.spaceAround,
                     children: [
                        Column(children: [const Text("Your Token"), Text("$myToken", style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold))]),
                        const Icon(Icons.arrow_forward),
                        Column(children: [const Text("Current"), Text("$currentToken", style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold))]),
                     ],
                   ),
                 )
              ],
            ),
            actions: [
               SizedBox(
                 width: double.infinity,
                 child: ElevatedButton(
                   style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
                   onPressed: () {
                      _isDialogOpen = false;
                      // Stop sound when "Go to Live Queue" is tapped
                      SoundService.stopLoop(); 
                      Navigator.pop(context);
                      // Navigate to Live Queue
                      navigatorKey.currentState?.push(
                        MaterialPageRoute(builder: (_) => const LiveQueueScreen(isStaff: false)),
                      );
                   },
                   child: Text(lang == 'ml' ? 'ക്യൂവിലേക്ക് പോകുക' : 'GO TO LIVE QUEUE', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                 ),
               )
            ],
          );
       }
     ).then((_) {
        _isDialogOpen = false; 
        SoundService.stopLoop(); // Ensure stopped if dialog closed otherwise
     });
  }

  void stopQueueMonitoring() {
    _queueSubscription?.cancel();
    _queueSubscription = null;
  }

  // ... Stream and Logging methods ...
  
  Stream<List<NotificationModel>> getUserNotifications(String userId) {
    return _firestore
        .collection('notifications')
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        return NotificationModel.fromMap(doc.data(), doc.id);
      }).toList();
    });
  }

  Future<void> markAsRead(String notificationId) async {
    try {
      await _firestore.collection('notifications').doc(notificationId).update({'isRead': true});
    } catch (e) {
      if (kDebugMode) print("Error marking read: $e");
    }
  }

  Future<void> logNotificationToDb({
    required String title,
    required String message, 
    required String notificationType, 
    String? relatedToken, 
    String? userId,
    DateTime? scheduledTime,
    String? status,
    String? appointmentId, 
    String? doctorName, 
    String? department, 
    String priority = 'medium',
    List<String>? targetUserIds, // Broadcast support
  }) async {
    
    // If targetUserIds is provided, we broadcast
    if (targetUserIds != null && targetUserIds.isNotEmpty) {
      final batch = _firestore.batch();
      
      for(String uid in targetUserIds) {
         DocumentReference docRef = _firestore.collection('notifications').doc(); // Auto ID
         batch.set(docRef, {
            'userId': uid, // Individual User ID
            'appointmentId': appointmentId,
            'type': notificationType,
            'title': title,
            'message': message,
            'relatedTokenNumber': relatedToken,
            'doctorName': doctorName,
            'department': department,
            'scheduledTime': scheduledTime != null ? Timestamp.fromDate(scheduledTime) : FieldValue.serverTimestamp(),
            'createdAt': FieldValue.serverTimestamp(),
            'sentAt': FieldValue.serverTimestamp(),
            'status': status ?? 'sent',
            'isRead': false,
            'priority': priority,
         });
      }
      
      try {
        await batch.commit();
      } catch (e) {
         if (kDebugMode) print('Failed to batch log: $e');
      }
      return;
    }


    // Single user fallback
    String? targetUserId = userId;
    if (targetUserId == null) {
       auth.User? user = auth.FirebaseAuth.instance.currentUser;
       targetUserId = user?.uid;
    }
    
    if (targetUserId == null) return;

    try {
      await _firestore.collection('notifications').add({
        'userId': targetUserId,
        'appointmentId': appointmentId,
        'type': notificationType, 
        'title': title,
        'message': message,
        'relatedTokenNumber': relatedToken,
        'doctorName': doctorName,
        'department': department,
        'scheduledTime': scheduledTime != null ? Timestamp.fromDate(scheduledTime) : FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'sentAt': FieldValue.serverTimestamp(),
        'status': status ?? 'sent',
        'isRead': false,
        'priority': priority,
      });
    } catch (e) {
      if (kDebugMode) print('Failed to log notification: $e');
    }
  }
}

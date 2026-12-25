import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:talker_flutter/talker_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/cafe.dart';
import '../../../core/result.dart';

class Services {
  final FirebaseAuth auth;
  final FirebaseFirestore db;
  final FirebaseMessaging push;
  final FirebaseDatabase realtime;
  final FirebaseStorage storage;
  final FirebaseAnalytics analytics;
  final SharedPreferences prefs;
  final Talker logger;
  final bool dev;
  final Map<String, Command> actions;
  Services(
    this.auth,
    this.db,
    this.push,
    this.realtime,
    this.storage,
    this.analytics,
    this.prefs,
    this.logger,
    this.dev,
    this.actions,
  );
  final secure = const FlutterSecureStorage();
  final notices = FlutterLocalNotificationsPlugin();
  String get uid => auth.currentUser?.uid ?? '';
  String get branch => prefs.getString('branch') ?? '';
  Future<void> select(String id) async {
    if (branch.isNotEmpty && uid.isNotEmpty && branch != id) {
      await push.unsubscribeFromTopic('promo_$branch').catchError((_) {});
    }
    await prefs.setString('branch', id);
    event('branch_selected', {'branch_id': id});
  }

  void event(String name, [Map<String, Object>? args]) {
    logger.info(name);
    analytics.logEvent(name: name, parameters: args).catchError((_) {});
  }

  Future<String> run(String op, [RowData data = const {}]) async {
    final r = await actions[op]!(data);
    return switch (r) {
      Success<String>(:final value) => value,
      Err<String>(:final failure) => throw failure.message,
    };
  }

  Stream<RowData?> get session => auth.authStateChanges().asyncExpand(
    (user) => Stream.value(user == null ? null : {'id': user.uid}),
  );
  Stream<RowData?> profile(String id) =>
      db.doc('users/$id').snapshots().map((d) => d.data());
  Stream<List<RowData>> collection(String name) => db
      .collection(name)
      .snapshots()
      .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
  Stream<List<RowData>> locks(String id) => db
      .collection('locks')
      .where('branchId', isEqualTo: id)
      .snapshots()
      .map((s) => s.docs.map((d) => d.data()).toList());
  Future<List<RowData>> range(String id, int start) async {
    final q = db
        .collection('orders')
        .where('branchId', isEqualTo: id)
        .orderBy('createdAt', descending: true)
        .where('createdAt', isGreaterThanOrEqualTo: start);
    final rows = <RowData>[];
    QueryDocumentSnapshot<RowData>? last;
    while (true) {
      final snap = await (last == null ? q : q.startAfterDocument(last))
          .limit(20)
          .get();
      rows.addAll(snap.docs.map((d) => d.data()));
      if (snap.docs.length < 20) return rows;
      last = snap.docs.last;
    }
  }

  Future<RowData?> getDoc(String path) async =>
      (await db.doc(path).get()).data();
  Future<void> sms(
    String phone,
    void Function(String) sent,
    void Function(String) error,
  ) async {
    await auth.verifyPhoneNumber(
      phoneNumber: phone,
      verificationCompleted: (credential) async {
        try {
          await auth.signInWithCredential(credential);
        } catch (_) {
          error('Не удалось выполнить вход');
        }
      },
      verificationFailed: (e) => error(e.message ?? 'Ошибка SMS'),
      codeSent: (id, _) => sent(id),
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<void> verify(String id, String code) async {
    await auth.signInWithCredential(
      PhoneAuthProvider.credential(verificationId: id, smsCode: code),
    );
  }

  Future<void> register(String name) async {
    await run('register', {'name': name});
    await auth.currentUser!.getIdToken(true);
    event('login', {'method': 'phone'});
  }

  Future<void> logout() async {
    final id = uid;
    if (id.isNotEmpty) {
      try {
        // The assignment and Admin SDK target FCM tokens, not Firebase Installation IDs.
        // ignore: deprecated_member_use
        final token = await push.getToken();
        if (token != null) {
          await db
              .doc('users/$id')
              .update({
                'fcmTokens': FieldValue.arrayRemove([token]),
              })
              .timeout(const Duration(seconds: 5));
        }
        if (branch.isNotEmpty) await push.unsubscribeFromTopic('promo_$branch');
      } catch (_) {
        logger.warning('FCM cleanup unavailable');
      }
    }
    await secure.delete(key: 'foodpoint.session');
    await auth.signOut();
  }

  Future<void> trackUser(RowData profile) async {
    final id = uid;
    if (id.isEmpty) return;
    try {
      final claims = (await auth.currentUser?.getIdTokenResult())?.claims;
      if (uid != id) return;
      if (claims?['role'] != profile['role'] ||
          claims?['branchId'] != profile['branchId']) {
        await run('register');
        if (uid != id) return;
        await auth.currentUser?.getIdToken(true);
      }
    } catch (_) {
      logger.warning('Role synchronization unavailable');
    }
    await secure.write(
      key: 'foodpoint.session',
      value: jsonEncode({'uid': id, 'role': profile['role']}),
    );
    await analytics.setUserProperty(name: 'role', value: profile['role']);
    await analytics.setUserProperty(
      name: 'loyalty_level',
      value: profile['loyaltyLevel'],
    );
    try {
      await push.requestPermission();
      if (uid != id) return;
      // The assignment and Admin SDK target FCM tokens, not Firebase Installation IDs.
      // ignore: deprecated_member_use
      await saveToken(await push.getToken());
      if (branch.isNotEmpty) {
        if (profile['notifySettings']?['promo'] == false) {
          await push.unsubscribeFromTopic('promo_$branch');
        } else {
          await push.subscribeToTopic('promo_$branch');
        }
      }
    } catch (_) {
      logger.warning('FCM unavailable');
    }
  }

  Future<void> saveToken(String? token) async {
    if (uid.isNotEmpty && token != null) {
      await db.doc('users/$uid').update({
        'fcmTokens': FieldValue.arrayUnion([token]),
      });
    }
  }

  Future<void> notifications(void Function(RowData) open) async {
    await notices.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null) open(jsonDecode(r.payload!));
      },
    );
    // The assignment and Admin SDK target FCM tokens, not Firebase Installation IDs.
    // ignore: deprecated_member_use
    push.onTokenRefresh.listen(saveToken);
    FirebaseMessaging.onMessageOpenedApp.listen((m) => open(m.data));
    FirebaseMessaging.onMessage.listen((m) {
      notices.show(
        id: m.hashCode,
        title: m.notification?.title,
        body: m.notification?.body,
        payload: jsonEncode(m.data),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'foodpoint',
            'Заказы и сообщения',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    });
    final initial = await push.getInitialMessage();
    if (initial != null) open(initial.data);
    final launch = await notices.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true &&
        launch?.notificationResponse?.payload != null) {
      open(jsonDecode(launch!.notificationResponse!.payload!));
    }
  }

  Stream<RowData> live(String path) => realtime
      .ref(path)
      .onValue
      .map((s) => Map<String, dynamic>.from(s.snapshot.value as Map? ?? {}));
  Stream<RowData> messages(String path) => realtime
      .ref(path)
      .orderByChild('createdAt')
      .limitToLast(100)
      .onValue
      .map((s) => Map<String, dynamic>.from(s.snapshot.value as Map? ?? {}));
  Future<void> signal(String path, bool? value) async {
    final node = realtime.ref('$path/$uid');
    if (value == true) await node.onDisconnect().remove();
    await node.set(value);
  }

  Future<void> readChat(String room) =>
      realtime.ref('support/$room/read/$uid').set(ServerValue.timestamp);
  Future<void> message(
    String room,
    String text,
    String? order,
    Uint8List? image,
  ) async {
    final msg = realtime.ref('support/$room/messages').push();
    if (image != null) {
      await storage
          .ref('support/$room/${msg.key}')
          .putData(image, SettableMetadata(contentType: 'image/jpeg'));
    }
    await msg.set({
      'text': text,
      'senderId': uid,
      'createdAt': ServerValue.timestamp,
      'orderId': order,
      'photo': image != null,
    });
  }

  Future<Uint8List?> photo(String room, String id) =>
      storage.ref('support/$room/$id').getData(5242880);
  Future<String> menuPhoto(Uint8List bytes) async {
    final f = storage.ref('menu/${DateTime.now().microsecondsSinceEpoch}.jpg');
    await f.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
    return f.getDownloadURL();
  }
}

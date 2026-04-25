import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

const MethodChannel quickTileChannel = MethodChannel('she_shield/quick_tile');
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final FlutterLocalNotificationsPlugin localNotificationsPlugin =
    FlutterLocalNotificationsPlugin();
String pendingEmergencyLaunchSource = '';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeLocalNotifications();
  runApp(const SosApp());
}

Future<void> initializeLocalNotifications() async {
  const AndroidInitializationSettings androidSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  const InitializationSettings settings = InitializationSettings(
    android: androidSettings,
  );

  final NotificationAppLaunchDetails? launchDetails =
      await localNotificationsPlugin.getNotificationAppLaunchDetails();
  final NotificationResponse? launchResponse = launchDetails?.notificationResponse;

  if (launchDetails?.didNotificationLaunchApp ?? false) {
    if (launchResponse?.actionId == 'sos_now' ||
        launchResponse?.payload == 'notification_sos') {
      pendingEmergencyLaunchSource = 'notification_sos';
    }
  }

  await localNotificationsPlugin.initialize(
    settings,
    onDidReceiveNotificationResponse: handleNotificationResponse,
  );
}

Future<void> handleNotificationResponse(NotificationResponse response) async {
  if (response.actionId == 'sos_now' || response.payload == 'notification_sos') {
    pendingEmergencyLaunchSource = 'notification_sos';
    await routeEmergencyLaunchFromSavedSession();
    return;
  }

  if (response.actionId == 'open_app') {
    await routeDashboardFromSavedSession();
  }
}

Future<void> routeEmergencyLaunchFromSavedSession() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final bool isLoggedIn = prefs.getBool('is_logged_in') ?? false;
  final String email = prefs.getString('user_email') ?? '';
  final NavigatorState? navigator = appNavigatorKey.currentState;

  if (navigator == null) {
    return;
  }

  if (isLoggedIn && email.isNotEmpty) {
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) => QuickSosLaunchPage(userEmail: email),
      ),
      (route) => false,
    );
  } else {
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) => const LoginPage(armSosOnLogin: true),
      ),
      (route) => false,
    );
  }
}

Future<void> routeDashboardFromSavedSession() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final bool isLoggedIn = prefs.getBool('is_logged_in') ?? false;
  final String email = prefs.getString('user_email') ?? '';
  final NavigatorState? navigator = appNavigatorKey.currentState;

  if (navigator == null) {
    return;
  }

  if (isLoggedIn && email.isNotEmpty) {
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) => SosHomePage(userEmail: email),
      ),
      (route) => false,
    );
  } else {
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) => const LoginPage(),
      ),
      (route) => false,
    );
  }
}

class SosApp extends StatelessWidget {
  const SosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'SOS Emergency',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE53935),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF120C1C),
        useMaterial3: true,
      ),
      home: const AppEntryGate(),
    );
  }
}

class AppEntryGate extends StatefulWidget {
  const AppEntryGate({super.key});

  @override
  State<AppEntryGate> createState() => _AppEntryGateState();
}

class _AppEntryGateState extends State<AppEntryGate> {
  bool isLoading = true;
  bool isLoggedIn = false;
  String savedEmail = '';
  String launchSource = '';

  @override
  void initState() {
    super.initState();
    loadSession();
  }

  Future<void> loadSession() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? source =
        await quickTileChannel.invokeMethod<String>('getLaunchSource');
    final String launchSource = source?.isNotEmpty == true
        ? source!
        : pendingEmergencyLaunchSource;

    if (!mounted) {
      return;
    }

    setState(() {
      isLoggedIn = prefs.getBool('is_logged_in') ?? false;
      savedEmail = prefs.getString('user_email') ?? '';
      this.launchSource = launchSource;
      isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (isLoggedIn && savedEmail.isNotEmpty) {
      if (launchSource == 'quick_settings_sos') {
        return QuickSosLaunchPage(userEmail: savedEmail);
      }
      if (launchSource == 'notification_sos') {
        pendingEmergencyLaunchSource = '';
        return QuickSosLaunchPage(userEmail: savedEmail);
      }

      return SosHomePage(
        userEmail: savedEmail,
        armSosOnOpen: launchSource == 'quick_settings_sos',
      );
    }

    return LoginPage(
      armSosOnLogin: launchSource == 'quick_settings_sos',
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    this.armSosOnLogin = false,
  });

  final bool armSosOnLogin;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class QuickSosLaunchPage extends StatefulWidget {
  const QuickSosLaunchPage({
    super.key,
    required this.userEmail,
  });

  final String userEmail;

  @override
  State<QuickSosLaunchPage> createState() => _QuickSosLaunchPageState();
}

class _QuickSosLaunchPageState extends State<QuickSosLaunchPage> {
  int countdown = 3;
  Timer? timer;
  bool cancelled = false;

  @override
  void initState() {
    super.initState();
    startLaunchCountdown();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void startLaunchCountdown() {
    timer = Timer.periodic(const Duration(seconds: 1), (value) {
      if (countdown == 1) {
        value.cancel();

        if (!mounted || cancelled) {
          return;
        }

        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => SosHomePage(
              userEmail: widget.userEmail,
              armSosOnOpen: true,
            ),
          ),
        );
        return;
      }

      setState(() {
        countdown--;
      });
    });
  }

  void cancelLaunch() {
    timer?.cancel();
    setState(() {
      cancelled = true;
    });

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (context) => SosHomePage(userEmail: widget.userEmail),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0711),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFFF5252),
                      Color(0xFFE53935),
                      Color(0xFF8E24AA),
                    ],
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.white,
                      size: 56,
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Quick SOS Activated',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Emergency launch started for ${widget.userEmail}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFFFEEF0),
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 2,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          '$countdown',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 56,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'SOS screen opening now',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: cancelLaunch,
                icon: const Icon(Icons.close),
                label: const Text('Cancel Quick SOS'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF120C1C),
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoginPageState extends State<LoginPage> {
  final GlobalKey<FormState> formKey = GlobalKey<FormState>();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  bool obscurePassword = true;
  bool isLoggingIn = false;

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (!formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      isLoggingIn = true;
    });

    await Future.delayed(const Duration(milliseconds: 900));

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_logged_in', true);
    await prefs.setString('user_email', emailController.text.trim());

    if (!mounted) {
      return;
    }

    setState(() {
      isLoggingIn = false;
    });

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (context) => SosHomePage(
          userEmail: emailController.text.trim(),
          armSosOnOpen: widget.armSosOnLogin,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF2A123A),
              Color(0xFF120C1C),
              Color(0xFF09060F),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFFE53935),
                            Color(0xFF8E24AA),
                          ],
                        ),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.shield_rounded,
                            color: Colors.white,
                            size: 42,
                          ),
                          SizedBox(height: 14),
                          Text(
                            'She Shield',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Login to access your personal SOS dashboard.',
                            style: TextStyle(
                              color: Color(0xFFF8EFFF),
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1328),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF3A2A52)),
                      ),
                      child: Form(
                        key: formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Welcome Back',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Sign in with your email and password.',
                              style: TextStyle(color: Color(0xFFD2C7E6)),
                            ),
                            const SizedBox(height: 20),
                            TextFormField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              style: const TextStyle(color: Colors.white),
                              decoration: _inputDecoration(
                                label: 'Email',
                                icon: Icons.mail_outline,
                              ),
                              validator: (value) {
                                final String text = (value ?? '').trim();
                                if (text.isEmpty) {
                                  return 'Enter your email';
                                }
                                if (!text.contains('@')) {
                                  return 'Enter a valid email';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: passwordController,
                              obscureText: obscurePassword,
                              style: const TextStyle(color: Colors.white),
                              decoration: _inputDecoration(
                                label: 'Password',
                                icon: Icons.lock_outline,
                                suffix: IconButton(
                                  onPressed: () {
                                    setState(() {
                                      obscurePassword = !obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    obscurePassword
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                    color: const Color(0xFFD2C7E6),
                                  ),
                                ),
                              ),
                              validator: (value) {
                                final String text = value ?? '';
                                if (text.isEmpty) {
                                  return 'Enter your password';
                                }
                                if (text.length < 6) {
                                  return 'Password must be at least 6 characters';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 22),
                            FilledButton(
                              onPressed: isLoggingIn ? null : login,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFE53935),
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(52),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: isLoggingIn
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'Login',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton(
                              onPressed: () {
                                emailController.text = 'demo@sheshield.com';
                                passwordController.text = '123456';
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFF8A80),
                                side: const BorderSide(color: Color(0xFF7B4BA3)),
                                minimumSize: const Size.fromHeight(48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: const Text('Use Demo Login'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFFD2C7E6)),
      prefixIcon: Icon(icon, color: const Color(0xFFFF8A80)),
      suffixIcon: suffix,
      filled: true,
      fillColor: const Color(0xFF120C1C),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFF3A2A52)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFF3A2A52)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
    );
  }
}

class EmergencyContact {
  const EmergencyContact({
    required this.name,
    required this.phoneNumber,
  });

  final String name;
  final String phoneNumber;
}

class SosHomePage extends StatefulWidget {
  const SosHomePage({
    super.key,
    required this.userEmail,
    this.armSosOnOpen = false,
  });

  final String userEmail;
  final bool armSosOnOpen;

  @override
  State<SosHomePage> createState() => _SosHomePageState();
}

class _SosHomePageState extends State<SosHomePage> with WidgetsBindingObserver {
  final List<EmergencyContact> closeContacts = [
    const EmergencyContact(name: 'No contacts yet', phoneNumber: 'Add from phonebook'),
  ];

  StreamSubscription<UserAccelerometerEvent>? shakeSubscription;
  Timer? countdownTimer;
  DateTime lastShakeTime = DateTime.now();
  final stt.SpeechToText speechToText = stt.SpeechToText();

  int countdownSeconds = 5;
  bool isCountingDown = false;
  bool isSendingSos = false;
  bool shakeDetectionOn = true;
  bool voiceTriggerOn = false;
  bool speechAvailable = false;
  String statusText = 'Add emergency contacts to get started';
  bool hasTriggeredTileLaunch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    startShakeDetection();
    setupVoiceTrigger();
    loadSavedContacts();
    handleQuickTileLaunch(initialCheck: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    shakeSubscription?.cancel();
    countdownTimer?.cancel();
    speechToText.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      handleQuickTileLaunch();
    }
  }

  Future<void> handleQuickTileLaunch({bool initialCheck = false}) async {
    final String? source =
        await quickTileChannel.invokeMethod<String>('getLaunchSource');

    if (!mounted || source != 'quick_settings_sos') {
      return;
    }

    await quickTileChannel.invokeMethod('clearLaunchSource');

    if (isCountingDown || isSendingSos) {
      return;
    }

    if (!hasRealContacts) {
      setState(() {
        statusText = 'Quick SOS opened. Add emergency contacts first.';
      });
      showMessage('Add emergency contacts first before using the SOS tile.');
      return;
    }

    if (initialCheck || !hasTriggeredTileLaunch) {
      hasTriggeredTileLaunch = true;
      setState(() {
        statusText = 'Quick Settings SOS activated';
      });
      startSosCountdown();
    }
  }

  Future<void> setupVoiceTrigger() async {
    speechAvailable = await speechToText.initialize(
      onStatus: (status) {
        if (voiceTriggerOn && status == 'notListening') {
          startVoiceListening();
        }
      },
      onError: (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          voiceTriggerOn = false;
          statusText = 'Voice trigger unavailable';
        });
      },
    );

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> toggleVoiceTrigger(bool enabled) async {
    if (!speechAvailable) {
      await setupVoiceTrigger();
    }

    if (!speechAvailable) {
      showMessage('Speech recognition is not available on this device.');
      return;
    }

    setState(() {
      voiceTriggerOn = enabled;
      statusText =
          enabled ? 'Say "help me" to trigger SOS' : 'Voice trigger off';
    });

    if (enabled) {
      startVoiceListening();
    } else {
      await speechToText.stop();
    }
  }

  void startVoiceListening() {
    if (!voiceTriggerOn || speechToText.isListening) {
      return;
    }

    speechToText.listen(
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: handleSpeechResult,
    );
  }

  void handleSpeechResult(SpeechRecognitionResult result) {
    final String words = result.recognizedWords.toLowerCase();

    if (words.contains('help me') ||
        words.contains('sos') ||
        words.contains('emergency')) {
      speechToText.stop();
      setState(() {
        statusText = 'Voice SOS detected';
      });
      startSosCountdown();
    }
  }

  void startShakeDetection() {
    shakeSubscription = userAccelerometerEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).listen(
      (event) {
        if (!shakeDetectionOn || isCountingDown || isSendingSos) {
          return;
        }

        final double force =
            sqrt(event.x * event.x + event.y * event.y + event.z * event.z);

        final bool isStrongShake = force > 18;
        final bool cooldownFinished =
            DateTime.now().difference(lastShakeTime).inSeconds > 3;

        if (isStrongShake && cooldownFinished) {
          lastShakeTime = DateTime.now();
          setState(() {
            statusText = 'Strong shake detected';
          });
          startSosCountdown();
        }
      },
      onError: (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          shakeDetectionOn = false;
          statusText = 'Shake sensor not available';
        });
      },
      cancelOnError: true,
    );
  }

  bool get hasRealContacts =>
      closeContacts.isNotEmpty && closeContacts.first.phoneNumber != 'Add from phonebook';

  Future<void> loadSavedContacts() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> savedContacts =
        prefs.getStringList('emergency_contacts') ?? <String>[];

    if (savedContacts.isEmpty || !mounted) {
      return;
    }

    final List<EmergencyContact> restoredContacts = savedContacts.map((item) {
      final Map<String, dynamic> json = jsonDecode(item) as Map<String, dynamic>;
      return EmergencyContact(
        name: json['name'] as String,
        phoneNumber: json['phoneNumber'] as String,
      );
    }).toList();

    setState(() {
      closeContacts
        ..clear()
        ..addAll(restoredContacts);
      statusText = 'Emergency contacts restored';
    });
  }

  Future<void> saveContacts() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<EmergencyContact> contactsToSave = hasRealContacts
        ? closeContacts
        : <EmergencyContact>[];

    final List<String> encodedContacts = contactsToSave
        .map(
          (contact) => jsonEncode({
            'name': contact.name,
            'phoneNumber': contact.phoneNumber,
          }),
        )
        .toList();

    await prefs.setStringList('emergency_contacts', encodedContacts);
  }

  Future<void> importEmergencyContacts() async {
    final fc.PermissionStatus permissionStatus =
        await fc.FlutterContacts.permissions.request(fc.PermissionType.read);

    if (permissionStatus != fc.PermissionStatus.granted) {
      showMessage('Contacts permission is required to choose emergency contacts.');
      return;
    }

    final List<fc.Contact> deviceContacts = await fc.FlutterContacts.getAll(
      properties: {fc.ContactProperty.phone},
    );

    final List<fc.Contact> contactsWithPhoneNumbers = deviceContacts
        .where((contact) => contact.phones.isNotEmpty)
        .toList()
      ..sort(
        (a, b) => (a.displayName ?? '').compareTo(b.displayName ?? ''),
      );

    if (!mounted) {
      return;
    }

    final List<EmergencyContact>? selectedContacts =
        await showModalBottomSheet<List<EmergencyContact>>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return _ContactPickerSheet(
          contacts: contactsWithPhoneNumbers,
          alreadySelected: hasRealContacts ? closeContacts : const [],
        );
      },
    );

    if (selectedContacts == null || selectedContacts.isEmpty) {
      return;
    }

    setState(() {
      closeContacts
        ..clear()
        ..addAll(selectedContacts.take(5));
      statusText = 'Emergency contacts updated';
    });

    await saveContacts();
  }

  void removeEmergencyContact(EmergencyContact contact) {
    setState(() {
      closeContacts.remove(contact);
      if (closeContacts.isEmpty) {
        closeContacts.add(
          const EmergencyContact(
            name: 'No contacts yet',
            phoneNumber: 'Add from phonebook',
          ),
        );
        statusText = 'Add emergency contacts to get started';
      } else {
        statusText = 'Emergency contact removed';
      }
    });

    saveContacts();
  }

  void startSosCountdown() {
    if (isCountingDown || isSendingSos) {
      return;
    }

    if (!hasRealContacts) {
      showMessage('Please add at least one emergency contact first.');
      return;
    }

    setState(() {
      countdownSeconds = 5;
      isCountingDown = true;
      statusText = 'SOS will start soon';
    });

    countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (countdownSeconds == 1) {
        timer.cancel();
        setState(() {
          isCountingDown = false;
        });
        sendSosAlert();
        return;
      }

      setState(() {
        countdownSeconds--;
      });
    });
  }

  void cancelSos() {
    countdownTimer?.cancel();
    setState(() {
      countdownSeconds = 5;
      isCountingDown = false;
      statusText = 'SOS cancelled';
    });
  }

  Future<void> sendSosAlert() async {
    setState(() {
      isSendingSos = true;
      statusText = 'Getting live location';
    });

    try {
      final Position position = await getCurrentLocation();
      final String mapsLink = createMapsLink(position);
      final String message =
          'SOS! I need help. My live location is:\n$mapsLink';

      await saveAlertToFirebase(position, message);
      await notifyNodeAlertRouter(position, message);
      await sendTwilioBackupSms(message);
      await notifyEmergencyServices(position);

      setState(() {
        statusText = 'Opening SMS with location';
      });

      await openSms(message);
      await Future.delayed(const Duration(seconds: 2));

      setState(() {
        statusText = 'Opening WhatsApp for primary contact';
      });

      await openWhatsApp(closeContacts.first.phoneNumber, message);
      await Future.delayed(const Duration(seconds: 2));

      setState(() {
        statusText = 'Calling close contact';
      });

      await callNumber(closeContacts.first.phoneNumber);
    } catch (error) {
      showMessage(error.toString());
      setState(() {
        statusText = 'Could not send SOS';
      });
    } finally {
      if (mounted) {
        setState(() {
          isSendingSos = false;
        });
      }
    }
  }

  Future<void> sendLocationOnly() async {
    if (!hasRealContacts) {
      showMessage('Please add emergency contacts first.');
      return;
    }

    try {
      setState(() {
        statusText = 'Getting live location';
      });

      final Position position = await getCurrentLocation();
      final String mapsLink = createMapsLink(position);
      final String message = 'My live location is:\n$mapsLink';

      await openSms(message);

      setState(() {
        statusText = 'Location ready to send';
      });
    } catch (error) {
      showMessage(error.toString());
      setState(() {
        statusText = 'Could not get location';
      });
    }
  }

  Future<void> sendLocationOnWhatsApp() async {
    if (!hasRealContacts) {
      showMessage('Please add emergency contacts first.');
      return;
    }

    try {
      setState(() {
        statusText = 'Preparing WhatsApp location message';
      });

      final Position position = await getCurrentLocation();
      final String mapsLink = createMapsLink(position);
      final String message = 'My live location is:\n$mapsLink';

      await openWhatsApp(closeContacts.first.phoneNumber, message);

      setState(() {
        statusText = 'WhatsApp message opened';
      });
    } catch (error) {
      showMessage(error.toString());
      setState(() {
        statusText = 'Could not open WhatsApp';
      });
    }
  }

  Future<void> openNearestPoliceStations() async {
    try {
      setState(() {
        statusText = 'Finding nearby police stations';
      });

      final Position position = await getCurrentLocation();
      final Uri policeUri = Uri.parse(
        'https://www.google.com/maps/search/police+station/'
        '@${position.latitude},${position.longitude},15z',
      );

      if (!await launchUrl(policeUri, mode: LaunchMode.externalApplication)) {
        showMessage('Could not open Google Maps.');
      }
    } catch (error) {
      showMessage(error.toString());
    }
  }

  Future<void> saveAlertToFirebase(Position position, String message) async {}

  Future<void> notifyNodeAlertRouter(Position position, String message) async {}

  Future<void> sendTwilioBackupSms(String message) async {}

  Future<void> notifyEmergencyServices(Position position) async {}

  Future<void> logout() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove('is_logged_in');
    await prefs.remove('user_email');
    await localNotificationsPlugin.cancel(4001);

    if (!mounted) {
      return;
    }

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginPage()),
      (route) => false,
    );
  }

  Future<Position> getCurrentLocation() async {
    final PermissionStatus permission =
        await Permission.locationWhenInUse.request();

    if (!permission.isGranted) {
      if (permission.isPermanentlyDenied) {
        await openAppSettings();
      }
      throw 'Location permission is required.';
    }

    final bool locationEnabled = await Geolocator.isLocationServiceEnabled();

    if (!locationEnabled) {
      throw 'Please turn on phone location/GPS.';
    }

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
  }

  String createMapsLink(Position position) {
    return 'https://www.google.com/maps/search/?api=1&query='
        '${position.latitude},${position.longitude}';
  }

  Future<void> openSms(String message) async {
    final String recipients =
        closeContacts.map((contact) => contact.phoneNumber).join(',');

    final Uri smsUri = Uri(
      scheme: 'sms',
      path: recipients,
      query: encodeQueryParameters({'body': message}),
    );

    if (!await launchUrl(smsUri)) {
      showMessage('Could not open SMS app.');
    }
  }

  Future<void> openWhatsApp(String phoneNumber, String message) async {
    final String cleanNumber = sanitizePhoneNumber(phoneNumber);
    final Uri whatsappUri = Uri.parse(
      'https://wa.me/$cleanNumber?text=${Uri.encodeComponent(message)}',
    );

    if (!await launchUrl(
      whatsappUri,
      mode: LaunchMode.externalApplication,
    )) {
      showMessage('Could not open WhatsApp.');
    }
  }

  Future<void> callNumber(String phoneNumber) async {
    final bool? callPlaced = await FlutterPhoneDirectCaller.callNumber(
      sanitizePhoneNumber(phoneNumber),
    );

    if (callPlaced != true) {
      showMessage('Could not place direct call.');
    }
  }

  String encodeQueryParameters(Map<String, String> params) {
    return params.entries
        .map(
          (entry) =>
              '${Uri.encodeComponent(entry.key)}=${Uri.encodeComponent(entry.value)}',
        )
        .join('&');
  }

  String sanitizePhoneNumber(String phoneNumber) {
    return phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
  }

  Future<void> enableLockScreenSosButton() async {
    final PermissionStatus notificationPermission =
        await Permission.notification.request();

    if (!notificationPermission.isGranted &&
        !notificationPermission.isLimited) {
      showMessage('Notification permission is required for the SOS button.');
      return;
    }

    const AndroidNotificationDetails androidNotificationDetails =
        AndroidNotificationDetails(
      'she_shield_lock_sos',
      'Lock Screen SOS',
      channelDescription: 'Persistent SOS notification for quick emergency access',
      importance: Importance.max,
      priority: Priority.high,
      ongoing: true,
      autoCancel: false,
      category: AndroidNotificationCategory.alarm,
      visibility: NotificationVisibility.public,
      actions: <AndroidNotificationAction>[
        AndroidNotificationAction(
          'sos_now',
          'SOS NOW',
          showsUserInterface: true,
          cancelNotification: false,
        ),
        AndroidNotificationAction(
          'open_app',
          'Open App',
          showsUserInterface: true,
          cancelNotification: false,
        ),
      ],
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidNotificationDetails,
    );

    await localNotificationsPlugin.show(
      4001,
      'She Shield SOS',
      'Tap SOS NOW from lock screen or notification shade',
      notificationDetails,
      payload: 'notification_sos',
    );

    if (!mounted) {
      return;
    }

    setState(() {
      statusText = 'Lock-screen SOS notification enabled';
    });
  }

  void showMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool sosDisabled = isCountingDown || isSendingSos;

    return Scaffold(
      backgroundColor: const Color(0xFF120C1C),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TopBanner(userEmail: widget.userEmail),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Logout'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFF8A80),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: enableLockScreenSosButton,
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Enable Lock Screen SOS Button'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7B1FA2),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _StatusCard(
                statusText: statusText,
                shakeDetectionOn: shakeDetectionOn,
                voiceTriggerOn: voiceTriggerOn,
                onShakeChanged: (value) {
                  setState(() {
                    shakeDetectionOn = value;
                    statusText = value
                        ? 'Shake detection enabled'
                        : 'Shake detection disabled';
                  });
                },
                onVoiceChanged: toggleVoiceTrigger,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: importEmergencyContacts,
                icon: const Icon(Icons.person_add),
                label: const Text('Choose Emergency Contacts'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE53935),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 36),
              Center(
                child: SizedBox(
                  width: 220,
                  height: 220,
                  child: ElevatedButton(
                    onPressed: sosDisabled ? null : startSosCountdown,
                    style: ElevatedButton.styleFrom(
                      shape: const CircleBorder(),
                      backgroundColor: const Color(0xFFE53935),
                      disabledBackgroundColor: const Color(0xFF8B2E33),
                      foregroundColor: Colors.white,
                      elevation: 18,
                      shadowColor: const Color(0xFFE53935),
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Color(0xFFFF6B6B),
                            Color(0xFFE53935),
                            Color(0xFFB71C1C),
                          ],
                          stops: [0.15, 0.65, 1],
                        ),
                      ),
                      child: Center(
                        child: isSendingSos
                            ? const CircularProgressIndicator(color: Colors.white)
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.warning_rounded, size: 48),
                                  const SizedBox(height: 8),
                                  Text(
                                    isCountingDown ? '$countdownSeconds' : 'SOS',
                                    style: const TextStyle(
                                      fontSize: 48,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    isCountingDown ? 'Starting now' : 'Tap for help',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (isCountingDown)
                FilledButton.icon(
                  onPressed: cancelSos,
                  icon: const Icon(Icons.close),
                  label: const Text('Cancel'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF120C1C),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              const SizedBox(height: 36),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.my_location,
                      label: 'Send Location',
                      onTap: sendLocationOnly,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.chat,
                      label: 'WhatsApp SOS',
                      onTap: sendLocationOnWhatsApp,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.local_police,
                      label: 'Police Nearby',
                      onTap: openNearestPoliceStations,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: SizedBox()),
                ],
              ),
              const SizedBox(height: 16),
              _ContactsCard(
                contacts: closeContacts,
                onCallContact: callNumber,
                onRemoveContact: removeEmergencyContact,
                hasRealContacts: hasRealContacts,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.statusText,
    required this.shakeDetectionOn,
    required this.voiceTriggerOn,
    required this.onShakeChanged,
    required this.onVoiceChanged,
  });

  final String statusText;
  final bool shakeDetectionOn;
  final bool voiceTriggerOn;
  final ValueChanged<bool> onShakeChanged;
  final ValueChanged<bool> onVoiceChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1328),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF3A2A52)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFFE53935),
                foregroundColor: Colors.white,
                child: Icon(Icons.shield),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      statusText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Text(
                      'Tap, shake hard, or say "help me"',
                      style: TextStyle(color: Color(0xFFD2C7E6)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          Row(
            children: [
              Expanded(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: shakeDetectionOn,
                  onChanged: onShakeChanged,
                  title: const Text('Shake'),
                ),
              ),
              Expanded(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: voiceTriggerOn,
                  onChanged: onVoiceChanged,
                  title: const Text('Voice'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(
        label,
        textAlign: TextAlign.center,
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFFFF8A80),
        side: const BorderSide(color: Color(0xFF7B4BA3)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        backgroundColor: const Color(0xFF1B1328),
      ),
    );
  }
}

class _ContactsCard extends StatelessWidget {
  const _ContactsCard({
    required this.contacts,
    required this.onCallContact,
    required this.onRemoveContact,
    required this.hasRealContacts,
  });

  final List<EmergencyContact> contacts;
  final Future<void> Function(String phoneNumber) onCallContact;
  final void Function(EmergencyContact contact) onRemoveContact;
  final bool hasRealContacts;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1328),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF3A2A52)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.contacts, color: Color(0xFFFF8A80)),
              SizedBox(width: 8),
              Text(
                'Emergency Contacts',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final EmergencyContact contact in contacts)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                contact.name,
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                contact.phoneNumber,
                style: const TextStyle(color: Color(0xFFD2C7E6)),
              ),
              trailing: hasRealContacts
                  ? Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Call ${contact.name}',
                          onPressed: () => onCallContact(contact.phoneNumber),
                          icon: const Icon(Icons.call, color: Color(0xFFFF8A80)),
                        ),
                        IconButton(
                          tooltip: 'Remove ${contact.name}',
                          onPressed: () => onRemoveContact(contact),
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Color(0xFFD2C7E6),
                          ),
                        ),
                      ],
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}

class _ContactPickerSheet extends StatefulWidget {
  const _ContactPickerSheet({
    required this.contacts,
    required this.alreadySelected,
  });

  final List<fc.Contact> contacts;
  final List<EmergencyContact> alreadySelected;

  @override
  State<_ContactPickerSheet> createState() => _ContactPickerSheetState();
}

class _TopBanner extends StatelessWidget {
  const _TopBanner({
    required this.userEmail,
  });

  final String userEmail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          colors: [
            Color(0xFFE53935),
            Color(0xFF8E24AA),
            Color(0xFF311B92),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'She Shield',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Logged in as $userEmail',
            style: const TextStyle(
              color: Color(0xFFF7EFFF),
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactPickerSheetState extends State<_ContactPickerSheet> {
  late List<EmergencyContact> selectedContacts;
  String searchText = '';

  @override
  void initState() {
    super.initState();
    selectedContacts = List<EmergencyContact>.from(widget.alreadySelected);
  }

  @override
  Widget build(BuildContext context) {
    final List<fc.Contact> filteredContacts = widget.contacts.where((contact) {
      final String name = (contact.displayName ?? '').toLowerCase();
      final String phoneText =
          contact.phones.map((phone) => phone.number).join(' ').toLowerCase();
      final String query = searchText.toLowerCase();
      return name.contains(query) || phoneText.contains(query);
    }).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose Emergency Contacts',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                hintText: 'Search contacts',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) {
                setState(() {
                  searchText = value;
                });
              },
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: filteredContacts.length,
                itemBuilder: (context, index) {
                  final fc.Contact contact = filteredContacts[index];
                  final String phoneNumber = contact.phones.first.number;
                  final EmergencyContact emergencyContact = EmergencyContact(
                    name: contact.displayName ?? 'Unnamed Contact',
                    phoneNumber: phoneNumber,
                  );
                  final bool isSelected = selectedContacts.any(
                    (item) => item.phoneNumber == emergencyContact.phoneNumber,
                  );

                  return CheckboxListTile(
                    value: isSelected,
                    title: Text(contact.displayName ?? 'Unnamed Contact'),
                    subtitle: Text(phoneNumber),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          if (!isSelected && selectedContacts.length < 5) {
                            selectedContacts.add(emergencyContact);
                          }
                        } else {
                          selectedContacts.removeWhere(
                            (item) =>
                                item.phoneNumber == emergencyContact.phoneNumber,
                          );
                        }
                      });
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.pop(context, selectedContacts),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Save Contacts'),
            ),
          ],
        ),
      ),
    );
  }
}

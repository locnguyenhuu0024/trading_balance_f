// File Name: main.dart
// File Path: lib/main.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'; // Dùng kIsWeb
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/navigation/main_navigation_shell.dart';
import 'core/navigation/screen_layout.dart';
import 'core/exchange/exchange_scope.dart';
import 'core/exchange/exchange_registry.dart';
import 'core/security/secure_storage_helper.dart';
import 'core/services/background_service.dart';
import 'core/theme/app_theme.dart';
import 'core/timezone/app_time_zone.dart';
import 'core/typography/app_text_scale.dart';
import 'core/widgets/app_page_transition.dart';
import 'core/widgets/app_startup.dart';
import 'features/fractal_tracker/presentation/providers/fractal_provider.dart';
import 'features/avatar/avatar_licenses.dart';
import 'features/avatar/domain/avatar_body.dart';
import 'features/avatar/domain/avatar_colors.dart';
import 'features/avatar/domain/avatar_display.dart';
import 'features/avatar/domain/avatar_model.dart';
import 'features/avatar/domain/avatar_motion.dart';
import 'features/avatar/domain/avatar_outfit.dart';
import 'features/portfolio/presentation/portfolio_screen.dart'
    show hideBalanceProvider;
import 'features/settings/presentation/settings_screen.dart';

@immutable
class AppStartupData {
  const AppStartupData({
    required this.secureStorage,
    required this.requireBiometrics,
    required this.hideBalanceDefault,
    required this.themeMode,
    required this.currency,
    required this.timeZoneId,
    required this.appTextScale,
    this.avatarEnabled = false,
    this.avatarModelId = defaultAvatarModelId,
    this.avatarColors = const {},
    this.avatarOutfits = const {},
    this.avatarBodies = const {},
    this.fractalCoins = const {},
    this.avatarFraming = AvatarFraming.full,
    this.avatarMotionLevel = AvatarMotionLevel.moderate,
    this.avatarScalePercent = AvatarScale.defaultPercent,
    this.selectedConnectionId = defaultConnectionId,
    this.screenLayout = const ScreenLayout(),
  });

  final SecureStorageHelper secureStorage;
  final bool requireBiometrics;
  final bool hideBalanceDefault;
  final ThemeMode themeMode;
  final String currency;
  final String timeZoneId;
  final double appTextScale;
  final bool avatarEnabled;
  final String avatarModelId;
  final Map<String, AvatarColors> avatarColors;
  final Map<String, List<String>> avatarOutfits;
  final Map<String, AvatarBody> avatarBodies;
  final Map<String, String> fractalCoins;
  final AvatarFraming avatarFraming;
  final AvatarMotionLevel avatarMotionLevel;
  final int avatarScalePercent;
  final String selectedConnectionId;
  final ScreenLayout screenLayout;
}

Future<AppStartupData> initializeAppStartup({
  bool isWeb = kIsWeb,
  Future<SharedPreferences> Function()? loadWebPreferences,
  SecureStorageHelper Function()? createNativeStorage,
  void Function()? initializeTimeZone,
  Future<void> Function()? retireLegacyBackgroundService,
}) async {
  try {
    (initializeTimeZone ?? AppTimeZone.initialize)();
  } catch (_) {
    debugPrint('Time-zone initialization failed; using the UTC fallback.');
  }

  // Retire the legacy background service before restoring app preferences.
  if (!isWeb) {
    try {
      await (retireLegacyBackgroundService ?? retireBackgroundService)();
    } catch (_) {
      debugPrint('Could not retire the legacy background service.');
    }
  }

  SecureStorageHelper helper;

  if (isWeb) {
    final prefs = await (loadWebPreferences ?? SharedPreferences.getInstance)();
    helper = WebStorageHelper(prefs);
  } else {
    helper = (createNativeStorage ?? _createNativeSecureStorage)();
  }

  bool bioAuth = false;
  bool hideBalanceDefault = false;
  String themeModeStr = 'system';
  String currencyStr = 'USD';
  String timeZoneId = AppTimeZone.defaultId;
  var appTextScale = AppTextScale.defaultScale;

  try {
    bioAuth = await helper.getBiometricAuth();
    hideBalanceDefault = await helper.getHideBalanceDefault();
    themeModeStr = await helper.getThemeMode();
    currencyStr = await helper.getCurrency();
    timeZoneId = await helper.getTimeZoneId();
  } catch (_) {
    debugPrint('Legacy preference restoration failed; using safe defaults.');
  }

  try {
    appTextScale = await helper.getAppTextScale();
  } catch (_) {
    debugPrint('App text-scale restoration failed; using the default.');
  }

  var avatarEnabled = false;
  try {
    avatarEnabled = await helper.getAvatarEnabled();
  } catch (_) {
    debugPrint('Avatar preference restoration failed; using the default.');
  }

  var avatarModelId = defaultAvatarModelId;
  try {
    avatarModelId = avatarModelById(await helper.getAvatarModelId()).id;
  } catch (_) {
    debugPrint('Avatar model restoration failed; using the default.');
  }

  var avatarOutfits = const <String, List<String>>{};
  try {
    avatarOutfits = decodeAvatarOutfits(await helper.getAvatarOutfitsJson());
  } catch (_) {
    debugPrint('Avatar outfit restoration failed; using defaults.');
  }

  var avatarColors = const <String, AvatarColors>{};
  try {
    avatarColors = decodeAvatarColorsWithOutfits(
      await helper.getAvatarColorsJson(),
      avatarOutfits,
    );
  } catch (_) {
    debugPrint('Avatar colour restoration failed; using defaults.');
  }

  var avatarBodies = const <String, AvatarBody>{};
  try {
    avatarBodies = decodeAvatarBodies(await helper.getAvatarBodiesJson());
  } catch (_) {
    debugPrint('Avatar body restoration failed; using defaults.');
  }

  var avatarFraming = AvatarFraming.full;
  try {
    avatarFraming = AvatarFraming.fromWire(await helper.getAvatarFraming());
  } catch (_) {
    debugPrint('Avatar framing restoration failed; using the default.');
  }

  var fractalCoins = const <String, String>{};
  try {
    fractalCoins = decodeFractalCoins(await helper.getFractalCoinsJson());
  } catch (_) {
    debugPrint('BMAG coin restoration failed; using the default.');
  }

  var avatarMotionLevel = AvatarMotionLevel.moderate;
  try {
    avatarMotionLevel = AvatarMotionLevel.fromWire(
      await helper.getAvatarMotion(),
    );
  } catch (_) {
    debugPrint('Avatar motion restoration failed; using the default.');
  }

  var avatarScalePercent = AvatarScale.defaultPercent;
  try {
    avatarScalePercent = await helper.getAvatarScale();
  } catch (_) {
    debugPrint('Avatar scale restoration failed; using the default.');
  }

  var selectedConnectionId = defaultConnectionId;
  try {
    selectedConnectionId = await helper.getSelectedConnectionId();
  } catch (_) {
    selectedConnectionId = defaultConnectionId;
  }

  var screenLayout = const ScreenLayout();
  try {
    screenLayout = ScreenLayout.decode(await helper.getScreenLayoutJson());
  } catch (_) {
    debugPrint('Screen layout restoration failed; using the default.');
  }

  final initialThemeMode = themeModeStr == 'dark'
      ? ThemeMode.dark
      : (themeModeStr == 'light' ? ThemeMode.light : ThemeMode.system);
  final initialTimeZoneId = AppTimeZone.normalizeId(timeZoneId);

  return AppStartupData(
    secureStorage: helper,
    requireBiometrics: isWeb ? false : bioAuth,
    hideBalanceDefault: hideBalanceDefault,
    themeMode: initialThemeMode,
    currency: currencyStr,
    timeZoneId: initialTimeZoneId,
    appTextScale: appTextScale,
    avatarEnabled: avatarEnabled,
    avatarModelId: avatarModelId,
    avatarColors: avatarColors,
    avatarOutfits: avatarOutfits,
    avatarBodies: avatarBodies,
    fractalCoins: fractalCoins,
    avatarFraming: avatarFraming,
    avatarMotionLevel: avatarMotionLevel,
    avatarScalePercent: avatarScalePercent,
    selectedConnectionId: selectedConnectionId,
    screenLayout: screenLayout,
  );
}

SecureStorageHelper _createNativeSecureStorage() {
  const storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  return SecureStorageHelper(storage);
}

Widget buildInitializedApp(AppStartupData startup, {Widget? home}) {
  return ProviderScope(
    overrides: [
      secureStorageProvider.overrideWithValue(startup.secureStorage),
      selectedConnectionIdProvider.overrideWith(
        (ref) =>
            ref
                .watch(exchangeRegistryProvider)
                .any(
                  (entry) =>
                      entry.profile.connectionId ==
                      startup.selectedConnectionId,
                )
            ? startup.selectedConnectionId
            : defaultConnectionId,
      ),
      initialScreenLayoutProvider.overrideWithValue(startup.screenLayout),
      hideBalanceProvider.overrideWith((ref) => startup.hideBalanceDefault),
      themeModeProvider.overrideWith((ref) => startup.themeMode),
      currencyProvider.overrideWith((ref) => startup.currency),
      appTimeZoneProvider.overrideWith((ref) => startup.timeZoneId),
      appTextScaleProvider.overrideWith((ref) => startup.appTextScale),
      avatarEnabledProvider.overrideWith((ref) => startup.avatarEnabled),
      avatarColorsProvider.overrideWith((ref) => startup.avatarColors),
      avatarOutfitsProvider.overrideWith((ref) => startup.avatarOutfits),
      avatarBodiesProvider.overrideWith((ref) => startup.avatarBodies),
      fractalCoinsProvider.overrideWith((ref) => startup.fractalCoins),
      avatarFramingProvider.overrideWith((ref) => startup.avatarFraming),
      avatarMotionLevelProvider.overrideWith(
        (ref) => startup.avatarMotionLevel,
      ),
      avatarScalePercentProvider.overrideWith(
        (ref) => startup.avatarScalePercent,
      ),
      avatarModelIdProvider.overrideWith(
        (ref) => avatarModelById(startup.avatarModelId).id,
      ),
    ],
    child: TradingBalanceApp(
      requireBiometrics: startup.requireBiometrics,
      home: home,
    ),
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerAvatarLicenses();
  runApp(
    AppStartup<AppStartupData>(
      initialize: initializeAppStartup,
      builder: (context, startup) => buildInitializedApp(startup),
    ),
  );
}

class TradingBalanceApp extends ConsumerWidget {
  final bool requireBiometrics;
  final Widget? home;

  const TradingBalanceApp({
    super.key,
    required this.requireBiometrics,
    this.home,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appTextScale = ref.watch(appTextScaleProvider);

    return MaterialApp(
      title: 'Crypto Portfolio',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light.copyWith(
        pageTransitionsTheme: AppPageTransitions.theme,
      ),
      darkTheme: AppTheme.dark.copyWith(
        pageTransitionsTheme: AppPageTransitions.theme,
      ),
      themeMode: ref.watch(themeModeProvider),
      builder: (context, child) {
        final mediaQuery = MediaQuery.maybeOf(context);
        final appChild = child ?? const SizedBox.shrink();
        if (mediaQuery == null) return appChild;

        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: AppTextScale.combine(
              mediaQuery.textScaler,
              appTextScale,
            ),
          ),
          child: DefaultTextStyle.merge(
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            child: appChild,
          ),
        );
      },
      home:
          home ??
          (requireBiometrics
              ? const BiometricAuthScreen()
              : const MainNavigationShell()),
    );
  }
}

class BiometricAuthScreen extends StatefulWidget {
  const BiometricAuthScreen({super.key});

  @override
  State<BiometricAuthScreen> createState() => _BiometricAuthScreenState();
}

class _BiometricAuthScreenState extends State<BiometricAuthScreen> {
  final LocalAuthentication auth = LocalAuthentication();
  bool _isAuthenticated = false;
  bool _isChecking = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _authenticate();
    });
  }

  Future<void> _authenticate() async {
    setState(() {
      _isChecking = true;
      _errorMessage = null;
    });

    bool authenticated = false;
    try {
      final bool canAuthenticateWithBiometrics = await auth.canCheckBiometrics;
      final bool canAuthenticate =
          canAuthenticateWithBiometrics || await auth.isDeviceSupported();

      if (!canAuthenticate) {
        setState(() {
          _isAuthenticated = true;
          _isChecking = false;
        });
        return;
      }

      authenticated = await auth.authenticate(
        localizedReason: 'Quét vân tay / FaceID để mở khoá OKX Tracker',
      );
    } on PlatformException catch (e) {
      authenticated = false;
      _errorMessage = 'Lỗi hệ thống: ${e.code}\n${e.message}';
    } catch (e) {
      authenticated = false;
      _errorMessage = 'Lỗi không xác định: $e';
    }

    if (mounted) {
      setState(() {
        _isAuthenticated = authenticated;
        _isChecking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_isAuthenticated) {
      return const MainNavigationShell();
    }
    if (_isChecking) {
      return const AppStartupStatusView(isLoading: true);
    }

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(AppTokens.space4),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline, size: 80, color: palette.ink),
                    const SizedBox(height: 24),
                    const Text(
                      'Ứng dụng đã bị khoá',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Vui lòng xác thực để bảo vệ tài sản',
                      style: TextStyle(color: palette.muted),
                    ),
                    const SizedBox(height: 32),

                    if (_errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: 24,
                          left: 32,
                          right: 32,
                        ),
                        child: Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.warning,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),

                    ElevatedButton.icon(
                      onPressed: _authenticate,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text(
                        'Mở khoá',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.ink,
                        foregroundColor: palette.onStrong,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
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
}

// ============================================================================
// LỚP LƯU TRỮ TRÊN WEB (DÀNH RIÊNG CHO MÔI TRƯỜNG WEB)
// BỀN VỮNG QUA CÁC LẦN RELOAD BẰNG SHARED_PREFERENCES
// ============================================================================
class WebStorageHelper extends SecureStorageHelper {
  final SharedPreferences _prefs;

  WebStorageHelper(this._prefs) : super(const FlutterSecureStorage());

  @override
  Future<String> getSelectedConnectionId() async =>
      _prefs.getString('SELECTED_CONNECTION_ID') ?? defaultConnectionId;

  @override
  Future<void> saveSelectedConnectionId(String id) async {
    if (!await _prefs.setString('SELECTED_CONNECTION_ID', id)) {
      throw StateError('Unable to save selected connection.');
    }
  }

  @override
  Future<String?> getBinanceApiKey() async =>
      _prefs.getString('BINANCE_API_KEY');

  @override
  Future<String?> getBinanceApiSecret() async =>
      _prefs.getString('BINANCE_API_SECRET');

  @override
  Future<void> saveBinanceCredentials({
    required String apiKey,
    required String apiSecret,
  }) => trackBinanceCredentialMutation(() async {
    final results = await Future.wait([
      _prefs.setString('BINANCE_API_KEY', apiKey),
      _prefs.setString('BINANCE_API_SECRET', apiSecret),
    ]);
    if (results.any((result) => !result)) {
      throw StateError('Unable to save Binance keys.');
    }
  });

  @override
  Future<void> clearBinanceCredentials() =>
      trackBinanceCredentialMutation(() async {
        final results = await Future.wait([
          _prefs.remove('BINANCE_API_KEY'),
          _prefs.remove('BINANCE_API_SECRET'),
        ]);
        if (results.any((result) => !result)) {
          throw StateError('Unable to clear Binance keys.');
        }
      });

  @override
  Future<void> saveOkxCredentials({
    required String apiKey,
    required String secretKey,
    required String passphrase,
  }) async {
    await trackOkxCredentialMutation(() async {
      await Future.wait([
        _prefs.setString('OKX_API_KEY', apiKey),
        _prefs.setString('OKX_SECRET_KEY', secretKey),
        _prefs.setString('OKX_PASSPHRASE', passphrase),
      ]);
    });
  }

  @override
  Future<bool> getHideBalanceDefault() async =>
      _prefs.getString('HIDE_BALANCE') == 'true';

  @override
  Future<bool> getBiometricAuth() async =>
      _prefs.getString('BIO_AUTH') == 'true';

  @override
  Future<String> getThemeMode() async =>
      _prefs.getString('THEME_MODE') ?? 'system';

  @override
  Future<String> getCurrency() async => _prefs.getString('CURRENCY') ?? 'USD';

  @override
  Future<String> getTimeZoneId() async =>
      AppTimeZone.normalizeId(_prefs.getString('TIME_ZONE_ID'));

  @override
  Future<double> getAppTextScale() async =>
      AppTextScale.normalize(_prefs.getString('APP_TEXT_SCALE'));

  @override
  Future<void> saveTimeZoneId(String timeZoneId) async {
    final didSave = await _prefs.setString(
      'TIME_ZONE_ID',
      AppTimeZone.normalizeId(timeZoneId),
    );
    if (!didSave) {
      throw StateError('Unable to save the time-zone preference on the web.');
    }
  }

  @override
  Future<void> saveAppTextScale(double scale) async {
    final didSave = await _prefs.setString(
      'APP_TEXT_SCALE',
      AppTextScale.normalize(scale).toString(),
    );
    if (!didSave) {
      throw StateError('Không thể lưu cỡ chữ ứng dụng trên Web.');
    }
  }

  @override
  Future<bool> getAvatarEnabled() async =>
      _prefs.getString('AVATAR_ENABLED') == 'true';

  @override
  Future<void> saveAvatarEnabled(bool enabled) async {
    final didSave = await _prefs.setString(
      'AVATAR_ENABLED',
      enabled.toString(),
    );
    if (!didSave) {
      throw StateError('Unable to save the avatar preference on the web.');
    }
  }

  @override
  Future<String?> getAvatarModelId() async =>
      _prefs.getString('AVATAR_MODEL_ID');

  @override
  Future<void> saveAvatarModelId(String id) async {
    final didSave = await _prefs.setString('AVATAR_MODEL_ID', id);
    if (!didSave) {
      throw StateError('Unable to save the avatar model on the web.');
    }
  }

  @override
  Future<String?> getAvatarColorsJson() async =>
      _prefs.getString('AVATAR_COLORS');

  @override
  Future<void> saveAvatarColorsJson(String json) async {
    if (!await _prefs.setString('AVATAR_COLORS', json)) {
      throw StateError('Unable to save avatar colours on the web.');
    }
  }

  @override
  Future<String?> getFractalCoinsJson() async =>
      _prefs.getString('FRACTAL_COINS');

  @override
  Future<void> saveFractalCoinsJson(String json) async {
    if (!await _prefs.setString('FRACTAL_COINS', json)) {
      throw StateError('Unable to save the BMAG coin on the web.');
    }
  }

  @override
  Future<String?> getDcaSimulationJson() async =>
      _prefs.getString('DCA_SIMULATION');

  @override
  Future<void> saveDcaSimulationJson(String json) async {
    if (!await _prefs.setString('DCA_SIMULATION', json)) {
      throw StateError('Unable to save the DCA terms on the web.');
    }
  }

  @override
  Future<String?> getScreenLayoutJson() async =>
      _prefs.getString('SCREEN_LAYOUT');

  @override
  Future<void> saveScreenLayoutJson(String json) async {
    if (!await _prefs.setString('SCREEN_LAYOUT', json)) {
      throw StateError('Unable to save the screen layout on the web.');
    }
  }

  @override
  Future<String?> getAvatarBodiesJson() async =>
      _prefs.getString('AVATAR_BODIES');

  @override
  Future<void> saveAvatarBodiesJson(String json) async {
    if (!await _prefs.setString('AVATAR_BODIES', json)) {
      throw StateError('Unable to save avatar bodies on the web.');
    }
  }

  @override
  Future<String?> getAvatarOutfitsJson() async =>
      _prefs.getString('AVATAR_OUTFITS');

  @override
  Future<void> saveAvatarOutfitsJson(String json) async {
    if (!await _prefs.setString('AVATAR_OUTFITS', json)) {
      throw StateError('Unable to save avatar outfits on the web.');
    }
  }

  @override
  Future<String?> getAvatarFraming() async =>
      _prefs.getString('AVATAR_FRAMING');

  @override
  Future<void> saveAvatarFraming(String framing) async {
    if (!await _prefs.setString('AVATAR_FRAMING', framing)) {
      throw StateError('Unable to save avatar framing on the web.');
    }
  }

  @override
  Future<String?> getAvatarMotion() async => _prefs.getString('AVATAR_MOTION');

  @override
  Future<void> saveAvatarMotion(String level) async {
    if (!await _prefs.setString('AVATAR_MOTION', level)) {
      throw StateError('Unable to save avatar motion on the web.');
    }
  }

  @override
  Future<int> getAvatarScale() async =>
      AvatarScale.normalize(_prefs.get('AVATAR_SCALE'));

  @override
  Future<void> saveAvatarScale(int percent) async {
    if (!await _prefs.setInt('AVATAR_SCALE', AvatarScale.normalize(percent))) {
      throw StateError('Unable to save avatar scale on the web.');
    }
  }

  @override
  Future<void> saveAppPreferences({
    required bool hideBalance,
    required bool bioAuth,
    required String themeMode,
    required String currency,
  }) async {
    await Future.wait([
      _prefs.setString('HIDE_BALANCE', hideBalance.toString()),
      _prefs.setString('BIO_AUTH', bioAuth.toString()),
      _prefs.setString('THEME_MODE', themeMode),
      _prefs.setString('CURRENCY', currency),
    ]);
  }

  @override
  Future<String?> getOkxApiKey() async => _prefs.getString('OKX_API_KEY');

  @override
  Future<String?> getOkxSecretKey() async => _prefs.getString('OKX_SECRET_KEY');

  @override
  Future<String?> getOkxPassphrase() async =>
      _prefs.getString('OKX_PASSPHRASE');

  @override
  Future<void> clearOkxCredentials() async {
    await trackOkxCredentialMutation(() async {
      await Future.wait([
        _prefs.remove('OKX_API_KEY'),
        _prefs.remove('OKX_SECRET_KEY'),
        _prefs.remove('OKX_PASSPHRASE'),
      ]);
    });
  }
}

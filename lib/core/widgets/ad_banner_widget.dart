import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdBannerWidget extends StatefulWidget {
  const AdBannerWidget({super.key});

  static const String _androidProdAdUnitId = 'ca-app-pub-8248852961173383/8631059168';
  static const String _iosProdAdUnitId = 'ca-app-pub-8248852961173383/4473949042';

  static const String _androidTestAdUnitId = 'ca-app-pub-3940256099942544/6300978111';
  static const String _iosTestAdUnitId = 'ca-app-pub-3940256099942544/2934735716';

  static String get adUnitId {
    if (kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _iosTestAdUnitId
          : _androidTestAdUnitId;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _iosProdAdUnitId
        : _androidProdAdUnitId;
  }

  /// Helper to decode AdMob numeric error codes into actionable diagnostic messages.
  static String describeAdError(int code) {
    switch (code) {
      case 0:
        return 'ERROR_CODE_INTERNAL_ERROR (Code 0): Google Play Services or AdMob SDK internal issue.';
      case 1:
        return 'ERROR_CODE_INVALID_REQUEST (Code 1): Invalid ad request. Check Ad Unit ID or account status.';
      case 2:
        return 'ERROR_CODE_NETWORK_ERROR (Code 2): Network connection failure.';
      case 3:
        return 'ERROR_CODE_NO_FILL (Code 3): No ad inventory available or ad serving restriction on account/unit.';
      default:
        return 'AdMob error code $code.';
    }
  }

  @override
  State<AdBannerWidget> createState() => _AdBannerWidgetState();
}

class _AdBannerWidgetState extends State<AdBannerWidget> with WidgetsBindingObserver {
  BannerAd? _bannerAd;
  bool _isAdLoaded = false;
  Timer? _retryTimer;
  int _retryAttempts = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadBannerAd();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      developer.log(
        '[AdBannerWidget] App resumed. Checking ad status (loaded: $_isAdLoaded)',
        name: 'AdBannerWidget',
      );
      if (!_isAdLoaded || _bannerAd == null) {
        _retryAttempts = 0;
        _loadBannerAd();
      }
    }
  }

  void _loadBannerAd() {
    _retryTimer?.cancel();
    _bannerAd?.dispose();
    _bannerAd = null;

    final currentAdUnitId = AdBannerWidget.adUnitId;
    final reqMsg = '[AdBannerWidget] Requesting banner ad with unit ID: $currentAdUnitId (Attempt: ${_retryAttempts + 1})';
    developer.log(reqMsg, name: 'AdBannerWidget');
    debugPrint(reqMsg);

    _bannerAd = BannerAd(
      adUnitId: currentAdUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          final successMsg = '[AdBannerWidget] Ad loaded successfully. ResponseInfo: ${ad.responseInfo}';
          developer.log(successMsg, name: 'AdBannerWidget');
          debugPrint(successMsg);
          if (mounted) {
            setState(() {
              _isAdLoaded = true;
              _retryAttempts = 0;
            });
          }
        },
        onAdFailedToLoad: (ad, error) {
          final diag = AdBannerWidget.describeAdError(error.code);
          final failMsg =
              '[AdBannerWidget] Ad failed to load: code=${error.code} ($diag), '
              'domain=${error.domain}, message="${error.message}", '
              'responseInfo=${error.responseInfo}';
          developer.log(failMsg, name: 'AdBannerWidget');
          debugPrint(failMsg);
          ad.dispose();
          if (mounted) {
            setState(() {
              _isAdLoaded = false;
              _bannerAd = null;
            });

            _retryAttempts++;
            // Exponential backoff capped at 60 seconds (15s, 30s, 45s, 60s max)
            final delaySeconds = (_retryAttempts * 15).clamp(15, 60);
            final retryMsg = '[AdBannerWidget] Scheduling retry #$_retryAttempts in ${delaySeconds}s';
            developer.log(retryMsg, name: 'AdBannerWidget');
            debugPrint(retryMsg);

            _retryTimer?.cancel();
            _retryTimer = Timer(Duration(seconds: delaySeconds), () {
              if (mounted) {
                _loadBannerAd();
              }
            });
          }
        },
      ),
    );

    _bannerAd?.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }

    return Container(
      alignment: Alignment.center,
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      child: AdWidget(ad: _bannerAd!),
    );
  }
}

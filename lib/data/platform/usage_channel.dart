import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The one channel to the Kotlin usage integration (see MainActivity.kt).
const usageChannel = MethodChannel('com.example.nokkam/usage_stats');

bool get isAndroidPlatform =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

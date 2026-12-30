# Debugging

## Debugging Strategy

### 1. Logging Strategy
- **Console Logging**: Debug prints during development (remove before release)
- **Structured Logging**: JSON format for production logs
- **Log Levels**: 
  - `debug`: Detailed debugging information
  - `info`: General application flow
  - `warn`: Potential issues, non-critical
  - `error`: Critical errors, app state affected
  - `fatal`: Unrecoverable errors

### 2. Flutter Debug Tools
```dart
// Enable debug mode in development
if (kDebugMode) {
  debugPrint('Application starting...');
}

// Toggle debug features
final bool isDebug = bool.fromEnvironment('dart.vm.product') == false;
```

### 3. Common Debugging Commands
```bash
# Run app in debug mode
flutter run --verbose

# Check for layout issues
flutter run -d chrome --enable-layer-baking

# Profile mode with timeline
flutter run --profile

# Inspect widget tree
flutter widgets debug

# Analyze profiling
flutter build profile --dart-define=profile_mode=true
```

### 4. Supabase Debugging
```bash
# Supabase local development
supabase start

# View logs
supabase logs

# Check database
supabase db status

# Edge functions
supabase functions log
```

### 5. Cloudflare R2 Debugging
```bash
# List uploaded files
r2 ls your-bucket-name

# Check file permissions
r2 info your-bucket-name

# Debug upload issues
r2 publish your-bucket-name /local/path
```

### 6. UI Debugging

#### Layout Issues
```dart
// Show debug outline
DecoratedBox(
  decoration: BoxDecoration(
    border: Border.all(color: Colors.red, width: 2),
  ),
  child: const Text('Debug Area'),
)

// Use LayoutBuilder for constraint debugging
LayoutBuilder(
  builder: (constraints) {
    print('Constraints: $constraints');
    return const Text('Content');
  },
)
```

#### State Management Debugging
```dart
// Add debug print to setState
void debugSetState(VoidCallback callback) {
  debugPrint('Before setState');
  callback();
  debugPrint('After setState');
}

// Use ValueNotifier for observable state
final _state = ValueNotifier<String>('');
```

### 7. Network Debugging

#### Intercept API Calls
```dart
// Use http_interceptor or similar
final client = http.Client();
client.addRequestModifier((request) {
  debugPrint('REQUEST: ${request.method} ${request.url}');
  return request;
});
```

#### Mock Server Responses
```dart
// Use mocktail for mocking
when(() => supabase.client.from('conversations').select(...))
  .thenAnswer((_) async => Future.value(mockData));
```

### 8. Performance Debugging

#### Flutter Performance Monitor
```bash
# Enable performance overlay
flutter run -d chrome --enable-swap-rgb888

# Track frame time
flutter profile --cprofile

# Memory tracking
dart allocate tracker
```

#### Common Performance Issues
- **Widget rebuilds**: Use const constructors, keys wisely
- **Image loading**: Use cached_network_image, set appropriate sizes
- **Database queries**: Add indexes, limit result sets
- **Network calls**: Cache responses, batch requests

### 9. Error Tracking

#### Sentry Integration
```dart
// Initialize Sentry
await Sentry.init(
  (options) {
    options.dsn = 'your-sentry-dsn';
    options.environment = kDebugMode ? 'development' : 'production';
  },
);

// Capture errors
try {
  // code that might fail
} catch (e, stack) {
  Sentry.captureException(e, stackTrace: stack);
}
```

#### Custom Error Handler
```dart
// Global error handler
void configurationErrorHandler(
  Flask?, {
  required VoidCallback onExit,
  required String exitCode,
}) {
  Sentry.captureException(error, stackTrace: stack);
  // Log and exit
  onExit();
}
```

### 10. Debug Checklist

#### Before Reporting Issues
- [ ] Reproduce the issue consistently
- [ ] Check for existing similar issues
- [ ] Gather environment details (Flutter version, device, OS)
- [ ] Collect relevant logs and error messages
- [ ] Test on clean state (no custom data)
- [ ] Verify app is updated to latest version

#### Issue Report Template
```
**Issue Title**: Brief description

**Steps to Reproduce**:
1. Step one
2. Step two
3. Step three

**Expected Behavior**: What should happen

**Actual Behavior**: What actually happens

**Environment**:
- Flutter Version: x.x.x
- Device: iPhone 14 / Pixel 7
- OS: iOS 17 / Android 13
- App Version: x.x.x

**Logs**:
```
[add log output here]
```
```

## Debugging Commands Summary

| Purpose | Command |
|---------|---------|
| Hot reload | `Ctrl+R` / `Cmd+R` |
| Hot restart | `Ctrl+Shift+R` / `Cmd+Shift+R` |
| Analyze code | `flutter analyze` |
| Format code | `flutter format` |
| Run tests | `flutter test` |
| Profile performance | `flutter profile` |
| Create build | `flutter build` |
| Check dependencies | `flutter pub outdated` |

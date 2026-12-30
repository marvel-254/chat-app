# Integrations

## Third-Party Services Integration

### 1. Supabase Integration

#### Authentication
- **Provider**: Supabase Auth
- **SDK**: `@supabase/supflutter`
- **Configuration**:
  ```dart
  final supaClient = Supabase.instance.client;
  ```

#### Database
- **Provider**: Supabase PostgreSQL
- **Real-time**: Enabled for conversation updates
- **Storage**: Bucket for media files

#### Edge Functions
- **Purpose**: Custom business logic
- **Deployment**: `supabase functions deploy`
- **Examples**:
  - Media processing
  - Notification triggers
  - User verification

### 2. Cloudflare R2 Integration

#### Media Storage
- **Bucket Name**: `bro-chat-media`
- **Access**: Via signed URLs
- **TTL**: 24 hours for public access

#### API Integration
```dart
// Upload file to R2
Future<String> uploadFile(
  String filePath,
  String bucketName,
) async {
  final file = File(filePath);
  final bytes = await file.readAsBytes();
  
  // Generate unique key
  final key = '${DateTime.now().millisecondsSinceEpoch}_${file.absolute.path.split('/').last}';
  
  // Upload to R2
  await CloudflareR2.putObject(
    bucketName,
    key,
    bytes,
    headers: {'Content-Type': mimeType},
  );
  
  // Return signed URL
  return await CloudflareR2.getSignedURL(bucketName, key, expiresIn: 86400);
}
```

### 3. Google Firebase Integration (Optional)

#### Crashlytics
```dart
// Initialize Crashlytics
await FlutterCrashlytics.instance.initialize();

// Report errors
FlutterCrashlytics.instance.recordError(error, stackValue);
```

#### Analytics
```dart
// Log events
FirebaseAnalytics.instance.logEvent(
  name: 'message_sent',
  parameters: {
    'conversation_id': conversationId,
    'message_type': messageType,
  },
);
```

### 4. OneSignal Integration (Push Notifications)

#### Initialization
```dart
// Initialize OneSignal
OneSignal.shared.setAppId('your-onesignal-app-id');
OneSignal.shared.setNotificationWillShowHandler((notification) {
  return OneSignalNotificationReceivedEvent(
    notification: notification,
    notificationOpened: notificationOpenedHandler,
  );
});
```

#### Notification Handling
```dart
// Handle notification tap
void notificationOpenedHandler(NotificationResponse notificationResponse) {
  final data = notificationResponse.notification.payload.additionalData;
  // Navigate to specific screen based on data
}
```

### 5. Cached Network Image Integration

#### Image Loading
```dart
// Use cached network image for performance
CachedNetworkImage(
  imageUrl: imageUrl,
  placeholder: (context, url) => const CircularProgressIndicator(),
  errorWidget: (context, url, error) => const Icon(Icons.error),
  fadeInDuration: const Duration(milliseconds: 300),
  fadeOutDuration: const Duration(milliseconds: 300),
)
```

### 6. Local Storage Integrations

#### Shared Preferences
```dart
// Store simple key-value pairs
await SharedPreferences.getInstance().then((prefs) {
  prefs.setString('last_selected_theme', 'dark');
  final theme = prefs.getString('last_selected_theme');
});
```

#### Hive Database
```dart
// Box for local data storage
final box = await Hive.openBox('user_prefs');
box.put('theme', 'dark');
final theme = box.get('theme');
```

### 7. Dart package integrations

#### connectivity_plus
```dart
// Check internet connectivity
final connectivity = Connectivity();
final status = await connectivity.checkConnectivity();
if (status == ConnectivityResult.none) {
  // Show offline message
}
```

#### device_info_plus
```dart
// Get device information
final deviceInfo = DeviceInfoPlugin();
final androidInfo = await deviceInfo.androidInfo;
```

#### url_launcher
```dart
// Launch URLs
await launchUrl(
  Uri.parse('https://example.com'),
  mode: LaunchMode.externalApplication,
);
```

### 8. WebRTC Integration (Calls)

#### PeerConnection Configuration
```dart
// WebRTC peer connection setup
final peerConnection = await createPeerConnection(
  iceServers: [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'turn:turn.example.com:3478', 'credential': 'token', 'username': 'user'},
  ],
);
```

#### Local Stream
```dart
// Local media stream for calls
final localStream = await navigator.mediaDevices.getUserMedia({
  audio: true,
  video: {
    facing: userFrontFacing ? 'user' : 'environment',
    width: {'ideal': 1280},
    height: {'ideal': 720},
  },
});
```

### 9. Analytics Integrations

#### Amplitude
```dart
// Initialize Amplitude
Amplitude.instance.initApiKey('your-amplitude-api-key');

// Track events
Amplitude.instance.logEvent(
  eventName: 'user_signup',
  properties: {
    'plan': 'free',
    'referral_code': referralCode,
  },
);
```

#### Mixpanel
```dart
// Initialize Mixpanel
await Mixpanel.instance.init(
  token: 'your-mixpanel-token',
  projectStripe: 'your-project-stripe',
);

// Track people
await Mixpanel.instance.people.set('$currentUserId', {
  'name': userName,
  'email': userEmail,
  '$last_seen': DateTime.now().millisecondsSinceEpoch,
});
```

### 10. Security Integrations

#### Flutter Security
```dart
// Key vault integration
await FlutterKeyVault.saveKey(
  keyName: 'encryption_key',
  value: base64Encode(encryptionKey),
);

final key = await FlutterKeyVault.getKey(keyName: 'encryption_key');
```

#### Permission Handler
```dart
// Handle system permissions
await Permission.notification.request();
final status = await Permission.camera.status;
if (status.isGranted) {
  // Proceed with camera access
}
```

## Integration Checklist

### Pre-Development
- [ ] Supabase project created and configured
- [ ] Cloudflare R2 bucket set up
- [ ] API keys and credentials generated
- [ ] Environment variables documented
- [ ] Security protocols reviewed

### Development
- [ ] SDKs installed and configured
- [ ] Authentication flows tested
- [ ] Database connections verified
- [ ] Media upload/download tested
- [ ] Push notifications configured
- [ ] Error handling implemented

### Post-Deployment
- [ ] All integrations functioning
- [ ] Performance metrics monitored
- [ ] Error rates acceptable
- [ ] User feedback incorporated
- [ ] Documentation updated

## Troubleshooting Common Integration Issues

| Issue | Solution |
|-------|----------|
| Auth token expiration | Refresh token automatically, handle 401 errors |
| Media upload fails | Check R2 bucket permissions, file size limits |
| Push notifications not received | Verify OneSignal config, notification permissions |
| Database RLS policies | Review and update security policies |
| Real-time not working | Check WebSocket connection, subscription status |
| API rate limits exceeded | Implement caching, batch requests |
| Offline mode not working | Ensure proper state management, queue actions |

## API Endpoints for Integrations

| Service | Endpoint | Description |
|---------|----------|-------------|
| Supabase Auth | `/auth/signup` | User registration |
| Supabase Auth | `/auth/login` | User login |
| Supabase REST | `/rest/*` | Database operations |
| Cloudflare R2 | `/media/upload` | File upload |
| OneSignal | `/notifications/subscribe` | Push subscription |
| WebRTC | `/calls/initiate` | Call initiation |

## Version Management

### Package Versioning
```yaml
# pubspec.yaml
dependencies:
  supabase_flutter: ^2.7.0
  cloudflare_dart: ^1.0.5
  firebase_core: ^3.6.0
  onesignal_flutter: ^5.0.1
  hive: ^2.2.3
```

### Update Strategy
- Check for updates weekly
- Review changelogs before updating
- Test updates in staging environment
- Monitor breaking changes
- Update documentation after changes

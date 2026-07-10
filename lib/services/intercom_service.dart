import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sound_stream/sound_stream.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'dart:convert';

class IntercomService {
  // Singleton Pattern
  static final IntercomService _instance = IntercomService._internal();
  factory IntercomService() => _instance;
  IntercomService._internal();

  // Audio streams
  final RecorderStream _recorder = RecorderStream();
  final PlayerStream _player = PlayerStream();

  // Connectivity
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool isOnline = false; // Indicates internet connectivity
  bool isOnlineModeActive = false; // User choice to connect online
  
  // WebSockets (Online mode)
  WebSocketChannel? _wsChannel;
  StreamSubscription? _wsSubscription;
  String currentRoomCode = "0000";
  String currentDeviceName = "Rider";
  
  // Configurable WebSocket server URL
  static const String serverBaseUrl = "ws://192.168.1.100:8080"; // Change this to your public WebSocket server

  // Offline (Nearby Connections fallback)
  final Set<String> _connectedPeers = {};
  bool isHost = false;
  bool isClient = false;
  
  // Audio state
  bool isMicRunning = false;
  bool isMuted = false;
  bool isVolBoostActive = false;
  
  static const int noiseGateThreshold = 750;

  // Streams for UI notifications
  final StreamController<List<String>> _peersController = StreamController<List<String>>.broadcast();
  Stream<List<String>> get peersStream => _peersController.stream;

  final StreamController<String> _statusController = StreamController<String>.broadcast();
  Stream<String> get statusStream => _statusController.stream;

  final StreamController<bool> _modeController = StreamController<bool>.broadcast();
  Stream<bool> get isOnlineModeStream => _modeController.stream;

  // Initialize Service
  Future<void> initAudio() async {
    try {
      await _recorder.initialize();
      await _player.initialize();

      // Listen to recorder input and stream it out
      _recorder.audioStream.listen((Uint8List data) {
        if (isMuted) return;
        if (_isBelowNoiseGate(data, noiseGateThreshold)) return;

        _broadcastAudio(data);
      });

      // Monitor network status dynamically
      _initConnectivity();
    } catch (e) {
      debugPrint("Error initializing audio: $e");
    }
  }

  // Network Monitoring
  void _initConnectivity() {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((List<ConnectivityResult> results) {
      final hasInternet = results.any((result) => result != ConnectivityResult.none);
      isOnline = hasInternet;
      
      debugPrint("Network state changed: Internet active = $isOnline");

      // Auto-fallback trigger
      if (isOnlineModeActive && !isOnline) {
        _fallbackToOffline();
      } else if (isOnlineModeActive && isOnline && _wsChannel == null) {
        _recoverOnlineConnection();
      }
    });
  }

  // Request Android Permissions
  Future<bool> requestPermissions() async {
    Map<Permission, PermissionStatus> statuses = await [
      Permission.microphone,
      Permission.location,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.nearbyWifiDevices,
    ].request();

    bool allGranted = true;
    statuses.forEach((permission, status) {
      if (!status.isGranted) {
        allGranted = false;
        debugPrint("Permission $permission denied.");
      }
    });
    return allGranted;
  }

  // --- ONLINE MODE LOGIC (WebSocket) ---

  Future<void> startOnlineMode(String roomCode, String deviceName, bool isHostRole) async {
    currentRoomCode = roomCode;
    currentDeviceName = deviceName;
    isHost = isHostRole;
    isOnlineModeActive = true;
    _modeController.add(true);

    if (!isOnline) {
      _statusController.add("No Internet! Starting Offline fallback directly.");
      _startOfflineFallback();
      return;
    }

    _statusController.add("Connecting online to Room $roomCode...");
    _connectWebSocket();
  }

  void _connectWebSocket() {
    try {
      // Connect to WebSocket server room endpoint
      final wsUri = Uri.parse("$serverBaseUrl/room/$currentRoomCode?name=$currentDeviceName");
      _wsChannel = WebSocketChannel.connect(wsUri);
      
      _statusController.add("Online room connected!");
      _startAudioStreaming();
      
      _wsSubscription = _wsChannel!.stream.listen(
        (data) {
          if (data is String) {
            // Handle control text messages (like active member lists)
            _handleWebSocketTextMessage(data);
          } else if (data is List<int>) {
            // Play incoming audio packets from room
            _playIncomingAudio(Uint8List.fromList(data));
          }
        },
        onError: (e) {
          debugPrint("WebSocket error: $e");
          _statusController.add("Online connection error. Retrying offline fallback...");
          _fallbackToOffline();
        },
        onDone: () {
          debugPrint("WebSocket closed.");
          if (isOnlineModeActive && isOnline) {
            _statusController.add("Connection lost. Reconnecting...");
            Future.delayed(const Duration(seconds: 3), _connectWebSocket);
          }
        },
      );
    } catch (e) {
      debugPrint("WebSocket connect exception: $e");
      _fallbackToOffline();
    }
  }

  // Parse control messages (JSON text) from the WebSocket server
  void _handleWebSocketTextMessage(String message) {
    try {
      final decoded = jsonDecode(message);
      if (decoded is Map<String, dynamic> && decoded['type'] == 'members_list') {
        final List<dynamic> members = decoded['members'] ?? [];
        final List<String> peerNames = members.map((e) => e.toString()).toList();
        
        // Remove our own callsign so we only list other riders in the group
        peerNames.remove(currentDeviceName);
        
        _connectedPeers.clear();
        _connectedPeers.addAll(peerNames);
        
        // Notify the UI stream with the updated list of names
        _peersController.add(_connectedPeers.toList());
      }
    } catch (e) {
      debugPrint("Error decoding WS message: $e");
    }
  }

  void _fallbackToOffline() {
    _statusController.add("Internet Connection Lost! Activating P2P Fallback...");
    _disconnectWebSocket();
    _startOfflineFallback();
  }

  void _recoverOnlineConnection() {
    _statusController.add("Internet Restored! Switching back to Online Intercom...");
    _stopOfflineFallback();
    _connectWebSocket();
  }

  void _startOfflineFallback() {
    if (isHost) {
      _statusController.add("Offline Fallback: Advertising P2P Host...");
      startHost(currentDeviceName);
    } else {
      _statusController.add("Offline Fallback: Scanning for Host...");
      startClient(currentDeviceName);
    }
  }

  void _stopOfflineFallback() {
    stopOfflineOnly();
  }

  void _disconnectWebSocket() {
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _wsChannel?.sink.close();
    _wsChannel = null;
  }

  // --- OFFLINE P2P LOGIC (Nearby Connections) ---

  // Host Offline
  Future<void> startHost(String deviceName) async {
    isHost = true;
    try {
      await Nearby().startAdvertising(
        deviceName,
        Strategy.P2P_CLUSTER,
        onConnectionInitiated: (String id, ConnectionInfo info) async {
          await Nearby().acceptConnection(
            id,
            onPayLoadRecieved: _onOfflinePayloadReceived,
            onPayloadTransferUpdate: (id, update) {},
          );
        },
        onConnectionResult: (String id, Status status) {
          if (status == Status.CONNECTED) {
            _connectedPeers.add(id);
            _peersController.add(_connectedPeers.toList());
            _statusController.add("Rider connected offline!");
            _startAudioStreaming();
          }
        },
        onDisconnected: (String id) {
          _connectedPeers.remove(id);
          _peersController.add(_connectedPeers.toList());
          if (_connectedPeers.isEmpty && !isOnlineModeActive) {
            _stopAudioStreaming();
          }
        },
      );
    } catch (e) {
      debugPrint("Host error: $e");
    }
  }

  // Join Offline
  Future<void> startClient(String deviceName) async {
    isClient = true;
    try {
      await Nearby().startDiscovery(
        deviceName,
        Strategy.P2P_CLUSTER,
        onEndpointFound: (String id, String name, String serviceId) async {
          Nearby().stopDiscovery();
          await Nearby().requestConnection(
            deviceName,
            id,
            onConnectionInitiated: (String id, ConnectionInfo info) async {
              await Nearby().acceptConnection(
                id,
                onPayLoadRecieved: _onOfflinePayloadReceived,
                onPayloadTransferUpdate: (id, update) {},
              );
            },
            onConnectionResult: (String id, Status status) {
              if (status == Status.CONNECTED) {
                _connectedPeers.add(id);
                _peersController.add(_connectedPeers.toList());
                _statusController.add("Joined group offline!");
                _startAudioStreaming();
              }
            },
            onDisconnected: (String id) {
              _connectedPeers.remove(id);
              _peersController.add(_connectedPeers.toList());
            },
          );
        },
        onEndpointLost: (String? id) {},
      );
    } catch (e) {
      debugPrint("Client discovery error: $e");
    }
  }

  // Stop Offline features
  Future<void> stopOfflineOnly() async {
    await Nearby().stopAdvertising();
    await Nearby().stopDiscovery();
    await Nearby().stopAllEndpoints();
    _connectedPeers.clear();
    _peersController.add([]);
    isHost = false;
    isClient = false;
  }

  // Global Disconnect
  Future<void> stopAll() async {
    isOnlineModeActive = false;
    _modeController.add(false);
    _disconnectWebSocket();
    await stopOfflineOnly();
    await _stopAudioStreaming();
    _statusController.add("Intercom disconnected.");
  }

  // --- AUDIO LOGIC ---

  void setMute(bool mute) {
    isMuted = mute;
    debugPrint("Mute state: $isMuted");
  }

  void setVolumeBoost(bool active) {
    isVolBoostActive = active;
  }

  bool get isRidingActive => _connectedPeers.isNotEmpty || isOnlineModeActive || isHost || isClient;

  Future<void> _startAudioStreaming() async {
    if (!isMicRunning) {
      await _recorder.start();
      await _player.start();
      isMicRunning = true;
      _statusController.add("Intercom active.");
    }
  }

  Future<void> _stopAudioStreaming() async {
    await _recorder.stop();
    await _player.stop();
    isMicRunning = false;
  }

  // Audio packet router (Internet vs P2P)
  void _broadcastAudio(Uint8List data) {
    if (isOnlineModeActive && _wsChannel != null) {
      // Send over Internet WebSocket
      _wsChannel!.sink.add(data);
    } else {
      // Send over Local Offline P2P
      for (String peerId in _connectedPeers) {
        Nearby().sendBytesPayload(peerId, data);
      }
    }
  }

  void _onOfflinePayloadReceived(String fromId, Payload payload) {
    if (payload.type == PayloadType.BYTES && payload.bytes != null) {
      _playIncomingAudio(Uint8List.fromList(payload.bytes!));
    }
  }

  void _playIncomingAudio(Uint8List audioData) {
    if (isVolBoostActive) {
      audioData = _applyVolumeBoost(audioData, 1.8);
    }
    _player.writeChunk(audioData);
  }

  // DSP filtering
  bool _isBelowNoiseGate(Uint8List data, int threshold) {
    int sampleCount = data.length ~/ 2;
    if (sampleCount == 0) return true;
    
    double sum = 0;
    for (int i = 0; i < sampleCount; i++) {
      int low = data[i * 2];
      int high = data[i * 2 + 1];
      int sample = (high << 8) | low;
      if (sample >= 32768) sample -= 65536;
      sum += sample.abs();
    }
    return (sum / sampleCount) < threshold;
  }

  Uint8List _applyVolumeBoost(Uint8List data, double gainFactor) {
    int sampleCount = data.length ~/ 2;
    if (sampleCount == 0) return data;
    
    Uint8List output = Uint8List(data.length);
    for (int i = 0; i < sampleCount; i++) {
      int low = data[i * 2];
      int high = data[i * 2 + 1];
      int sample = (high << 8) | low;
      if (sample >= 32768) sample -= 65536;
      
      int boostedSample = (sample * gainFactor).round();
      if (boostedSample > 32767) {
        boostedSample = 32767;
      } else if (boostedSample < -32768) {
        boostedSample = -32768;
      }
      
      if (boostedSample < 0) boostedSample += 65536;
      output[i * 2] = boostedSample & 0xFF;
      output[i * 2 + 1] = (boostedSample >> 8) & 0xFF;
    }
    return output;
  }

  void dispose() {
    _connectivitySubscription?.cancel();
    _disconnectWebSocket();
  }
}

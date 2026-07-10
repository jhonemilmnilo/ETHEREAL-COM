import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../core/theme.dart';
import '../../services/intercom_service.dart';

class IntercomScreen extends StatefulWidget {
  const IntercomScreen({super.key});

  @override
  State<IntercomScreen> createState() => _IntercomScreenState();
}

class _IntercomScreenState extends State<IntercomScreen> with SingleTickerProviderStateMixin {
  final IntercomService _intercomService = IntercomService();
  
  bool isRiding = false;
  bool isMuted = false;
  bool isVolBoost = false;
  bool isOnlineMode = false; // Displays if online connection is active
  bool isHostRole = true; // Selected role for hosting vs joining
  
  String statusMessage = "Ready to connect";
  List<String> connectedPeers = [];
  
  // Controllers
  final TextEditingController _roomController = TextEditingController(text: "5555");
  final TextEditingController _nameController = TextEditingController(text: "Rider ${Random().nextInt(900) + 100}");
  
  // Subscriptions
  StreamSubscription? _statusSub;
  StreamSubscription? _peersSub;
  StreamSubscription? _modeSub;
  
  // Visualizer & Pulse animations
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  final List<double> _waveHeights = List.filled(5, 10.0);
  Timer? _waveTimer;
  final Random _random = Random();

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.2).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    
    _initIntercomService();
    
    // Wave Visualizer loop
    _waveTimer = Timer.periodic(const Duration(milliseconds: 150), (timer) {
      if (isRiding && !isMuted) {
        setState(() {
          for (int i = 0; i < _waveHeights.length; i++) {
            _waveHeights[i] = 10.0 + _random.nextDouble() * 30.0;
          }
        });
      } else {
        setState(() {
          _waveHeights.fillRange(0, _waveHeights.length, 6.0);
        });
      }
    });
  }

  Future<void> _initIntercomService() async {
    await _intercomService.initAudio();
    
    _statusSub = _intercomService.statusStream.listen((status) {
      setState(() {
        statusMessage = status;
      });
    });
    
    _peersSub = _intercomService.peersStream.listen((peers) {
      setState(() {
        connectedPeers = peers;
      });
    });

    _modeSub = _intercomService.isOnlineModeStream.listen((mode) {
      setState(() {
        isOnlineMode = mode;
      });
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _waveTimer?.cancel();
    _statusSub?.cancel();
    _peersSub?.cancel();
    _modeSub?.cancel();
    _roomController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _startRide() async {
    FocusScope.of(context).unfocus();
    
    // Request hardware permissions
    bool permissionsGranted = await _intercomService.requestPermissions();
    if (!permissionsGranted) {
      setState(() {
        statusMessage = "Permissions required for intercom.";
      });
      return;
    }

    setState(() {
      isRiding = true;
      _pulseController.repeat(reverse: true);
    });

    // Start online connection with fallback to offline P2P
    await _intercomService.startOnlineMode(
      _roomController.text.trim(),
      _nameController.text.trim(),
      isHostRole,
    );
  }

  Future<void> _stopRide() async {
    setState(() {
      isRiding = false;
      _pulseController.stop();
    });
    await _intercomService.stopAll();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MotoTheme.background,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0),
          child: Column(
            children: [
              const SizedBox(height: 15),
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.radio, color: MotoTheme.neonGreen, size: 24),
                      const SizedBox(width: 8),
                      Text(
                        'ETHEREAL',
                        style: GoogleFonts.orbitron(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: MotoTheme.neonGreen,
                        ),
                      ),
                    ],
                  ),
                  // Connection Mode Badge
                  if (isRiding)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: isOnlineMode 
                            ? MotoTheme.neonGreen.withOpacity(0.1) 
                            : Colors.amber.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isOnlineMode ? MotoTheme.neonGreen : Colors.amber,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isOnlineMode ? LucideIcons.globe : LucideIcons.wifiOff,
                            color: isOnlineMode ? MotoTheme.neonGreen : Colors.amber,
                            size: 12,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isOnlineMode ? 'ONLINE MODE' : 'OFFLINE FALLBACK',
                            style: GoogleFonts.shareTechMono(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isOnlineMode ? MotoTheme.neonGreen : Colors.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const Spacer(),

              // FORM INPUTS (Only visible when disconnected/not riding)
              if (!isRiding) ...[
                _buildFormSection(),
                const Spacer(),
              ],

              // PULSE CIRCLE BUTTON (Controls riding state)
              GestureDetector(
                onTap: isRiding ? _stopRide : _startRide,
                child: AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) {
                    return Container(
                      width: 200,
                      height: 200,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: isRiding
                                ? (isOnlineMode ? MotoTheme.neonGreen : Colors.amber)
                                    .withOpacity(0.25 * _pulseAnimation.value)
                                : MotoTheme.neonGreen.withOpacity(0.05),
                            blurRadius: isRiding ? 40 : 15,
                            spreadRadius: isRiding ? 5 : 1,
                          ),
                        ],
                        border: Border.all(
                          color: isRiding
                              ? (isOnlineMode ? MotoTheme.neonGreen : Colors.amber)
                              : MotoTheme.neonGreen.withOpacity(0.3),
                          width: 4,
                        ),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              isRiding ? LucideIcons.stopCircle : LucideIcons.playCircle,
                              color: isRiding ? Colors.redAccent : MotoTheme.neonGreen,
                              size: 32,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              isRiding ? 'STOP RIDE' : 'START RIDE',
                              style: GoogleFonts.orbitron(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                fontStyle: FontStyle.italic,
                                color: Colors.white,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isRiding 
                                  ? (isOnlineMode ? "ROOM ${_roomController.text}" : "P2P CONNECTED")
                                  : "TAP TO START",
                              style: GoogleFonts.shareTechMono(
                                fontSize: 11,
                                color: MotoTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 30),

              // STATUS BAR TEXT
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  statusMessage,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.shareTechMono(
                    fontSize: 14,
                    color: isRiding ? MotoTheme.neonCyan : MotoTheme.neonCyan.withOpacity(0.6),
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // AUDIO VISUALIZATION
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_waveHeights.length, (index) {
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: 5,
                    height: _waveHeights[index],
                    decoration: BoxDecoration(
                      color: isRiding 
                          ? (isOnlineMode ? MotoTheme.neonCyan : Colors.amber)
                          : MotoTheme.neonCyan.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  );
                }),
              ),

              const SizedBox(height: 30),

              // CONNECTED RIDERS LIST (Only visible when riding)
              if (isRiding) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isOnlineMode ? 'ROOM MEMBERS' : 'OFFLINE PEERS (${connectedPeers.length})',
                      style: GoogleFonts.orbitron(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: MotoTheme.textMuted,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const Icon(LucideIcons.users, color: MotoTheme.textMuted, size: 14),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: connectedPeers.isEmpty
                      ? Center(
                          child: Text(
                            isOnlineMode 
                                ? "Waiting for other riders to join room..." 
                                : "No riders detected nearby offline",
                            style: GoogleFonts.shareTechMono(
                              fontSize: 12,
                              color: MotoTheme.textMuted.withOpacity(0.4),
                            ),
                          ),
                        )
                      : ListView.builder(
                          physics: const BouncingScrollPhysics(),
                          itemCount: connectedPeers.length,
                          itemBuilder: (context, index) {
                            final name = connectedPeers[index];
                            return _buildRiderCard(
                              name, 
                              isOnlineMode ? 'ONLINE' : 'P2P RANGE', 
                              index == 0, 
                              false,
                            );
                          },
                        ),
                ),
              ] else ...[
                const Spacer(),
              ],

              // BOTTOM ACTION BUTTONS
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Row(
                  children: [
                    // Mute Button
                    Expanded(
                      child: _buildActionButton(
                        label: 'MUTE MIC',
                        icon: isMuted ? LucideIcons.micOff : LucideIcons.mic,
                        isActive: isMuted,
                        onTap: () {
                          setState(() {
                            isMuted = !isMuted;
                            _intercomService.setMute(isMuted);
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Volume Boost Button
                    Expanded(
                      child: _buildActionButton(
                        label: 'VOL BOOST',
                        icon: LucideIcons.volume2,
                        isActive: isVolBoost,
                        onTap: () {
                          setState(() {
                            isVolBoost = !isVolBoost;
                            _intercomService.setVolumeBoost(isVolBoost);
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Input form styling
  Widget _buildFormSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MotoTheme.glassSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: MotoTheme.glassBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "INTERCOM SETTINGS",
            style: GoogleFonts.orbitron(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: MotoTheme.neonGreen,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 15),
          // Rider Name
          _buildTextField(
            controller: _nameController,
            label: "RIDER CALLSIGN",
            icon: LucideIcons.user,
            hint: "Enter rider name",
          ),
          const SizedBox(height: 12),
          // Room Code
          _buildTextField(
            controller: _roomController,
            label: "ONLINE ROOM CODE",
            icon: LucideIcons.hash,
            hint: "Enter 4-digit code",
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 15),
          
          // Host vs Join selector
          Text(
            "CHOOSE INTERCOM ROLE",
            style: GoogleFonts.shareTechMono(
              fontSize: 9,
              color: MotoTheme.textMuted,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => isHostRole = true),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isHostRole ? MotoTheme.neonGreen.withOpacity(0.15) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isHostRole ? MotoTheme.neonGreen : Colors.white.withOpacity(0.1),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        "HOST RIDE",
                        style: GoogleFonts.orbitron(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isHostRole ? MotoTheme.neonGreen : Colors.white60,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => isHostRole = false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: !isHostRole ? MotoTheme.neonCyan.withOpacity(0.15) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: !isHostRole ? MotoTheme.neonCyan : Colors.white.withOpacity(0.1),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        "JOIN RIDE",
                        style: GoogleFonts.orbitron(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: !isHostRole ? MotoTheme.neonCyan : Colors.white60,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.shareTechMono(
            fontSize: 9,
            color: MotoTheme.textMuted,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          style: GoogleFonts.shareTechMono(color: Colors.white, fontSize: 15),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: GoogleFonts.shareTechMono(color: Colors.white30, fontSize: 14),
            prefixIcon: Icon(icon, color: MotoTheme.neonCyan.withOpacity(0.7), size: 16),
            filled: true,
            fillColor: Colors.white.withOpacity(0.03),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: MotoTheme.neonCyan),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRiderCard(String name, String statusText, bool isLead, bool isMuted) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: MotoTheme.glassSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MotoTheme.glassBorder, width: 1),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: Colors.white.withOpacity(0.08),
            radius: 18,
            child: Icon(
              isLead ? LucideIcons.shieldAlert : LucideIcons.user,
              color: isLead ? MotoTheme.neonGreen : Colors.white.withOpacity(0.6),
              size: 16,
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: GoogleFonts.orbitron(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: isLead ? MotoTheme.neonGreen : Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                statusText,
                style: GoogleFonts.inter(
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  color: isOnlineMode ? MotoTheme.neonCyan : Colors.amber,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const Spacer(),
          Icon(
            isOnlineMode ? LucideIcons.cloudLightning : LucideIcons.signal,
            color: isOnlineMode ? MotoTheme.neonCyan : MotoTheme.neonGreen,
            size: 16,
          ),
          const SizedBox(width: 14),
          Icon(
            isMuted ? LucideIcons.micOff : LucideIcons.mic,
            color: isMuted ? Colors.red.withOpacity(0.7) : Colors.white.withOpacity(0.6),
            size: 16,
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    IconData displayIcon = icon;
    if (label == 'MUTE MIC') {
      displayIcon = isActive ? LucideIcons.micOff : LucideIcons.mic;
    } else if (label == 'VOL BOOST') {
      displayIcon = isActive ? LucideIcons.volume2 : LucideIcons.volumeX;
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 75,
        decoration: BoxDecoration(
          color: isActive ? MotoTheme.neonGreen.withOpacity(0.15) : MotoTheme.glassSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isActive ? MotoTheme.neonGreen : MotoTheme.glassBorder,
            width: 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              displayIcon,
              color: isActive ? MotoTheme.neonGreen : Colors.white.withOpacity(0.8),
              size: 20,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: GoogleFonts.orbitron(
                fontSize: 8,
                fontWeight: FontWeight.bold,
                color: isActive ? MotoTheme.neonGreen : Colors.white.withOpacity(0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

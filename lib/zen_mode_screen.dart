import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'dart:ui';
import 'dart:async';
import 'dart:math';
import 'providers.dart';

class ZenModeScreen extends StatefulWidget {
  final Quote quote;
  const ZenModeScreen({super.key, required this.quote});

  @override
  State<ZenModeScreen> createState() => _ZenModeScreenState();
}

class _ZenModeScreenState extends State<ZenModeScreen> with TickerProviderStateMixin {
  // Breathing Animation
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;
  late Animation<Color?> _colorAnimation;
  bool _isBreathingIn = true;

  // TTS Engine
  final FlutterTts _flutterTts = FlutterTts();

  // Activity Session Variables
  bool _uiVisible = true;
  Timer? _uiTimer;
  Timer? _sessionTimer;
  final int _totalSessionSeconds = 60; // 1-minute meditation
  int _secondsElapsed = 0;
  bool _isSessionComplete = false;
  
  // UI Enhancement
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 4));
    
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _initZenActivity();
  }

  void _initZenActivity() async {
    // Set up Breathing Animations
    _scaleAnimation = Tween<double>(begin: 0.7, end: 1.4).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine)
    );

    _opacityAnimation = Tween<double>(begin: 0.2, end: 0.8).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine)
    );
    
    _colorAnimation = ColorTween(
      begin: const Color(0xFF64B5F6), // Calm blue for breathe in
      end: const Color(0xFFFFB74D),   // Warm amber for breathe out
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine));

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => _isBreathingIn = false);
        if (!_isSessionComplete) HapticFeedback.lightImpact(); 
        _controller.reverse();
      } else if (status == AnimationStatus.dismissed) {
        setState(() => _isBreathingIn = true);
        if (!_isSessionComplete) HapticFeedback.lightImpact(); 
        _controller.forward();
      }
    });

    _controller.forward();
    _startUiTimer();

    // 2. Initialize Soothing TTS
    await _flutterTts.setLanguage("en-US");
    await _flutterTts.setPitch(0.85); 
    await _flutterTts.setSpeechRate(0.35); 

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && !_isSessionComplete) {
        _flutterTts.speak("Take a deep breath... ${widget.quote.text}... By ${widget.quote.author}");
      }
    });

    // 3. Start Session Timer
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _secondsElapsed++;
          if (_secondsElapsed >= _totalSessionSeconds) {
            _completeSession();
          }
        });
      }
    });
  }

  void _completeSession() async {
    _sessionTimer?.cancel();
    _controller.stop(); 
    setState(() => _isSessionComplete = true);
    
    HapticFeedback.heavyImpact(); 
    await _flutterTts.speak("Mindfulness achieved. Carry this peace with you.");
    
    setState(() => _uiVisible = true);
  }

  void _startUiTimer() {
    if (_isSessionComplete) return; 
    _uiTimer?.cancel();
    setState(() => _uiVisible = true);
    _uiTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_isSessionComplete) setState(() => _uiVisible = false);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _pulseController.dispose();
    _uiTimer?.cancel();
    _sessionTimer?.cancel();
    _flutterTts.stop();
    super.dispose();
  }

  Widget _buildBackground(dynamic backgroundData) {
    if (backgroundData is String) {
      return Image.network(backgroundData, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
    } else {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: backgroundData as List<Color>,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    
    final bgData = _isSessionComplete 
        ? 'https://images.unsplash.com/photo-1528318269466-69d9551c6b12?q=80&w=1000&auto=format&fit=crop' 
        : themeProvider.backgrounds[themeProvider.backgroundIndex];
        
    final double progress = _secondsElapsed / _totalSessionSeconds;
    final int timeRemaining = _totalSessionSeconds - _secondsElapsed;
    final String timeDisplay = '${timeRemaining ~/ 60}:${(timeRemaining % 60).toString().padLeft(2, '0')}';

    return Scaffold(
      body: GestureDetector(
        onTap: _startUiTimer,
        child: Stack(
          children: [
            // --- LAYER 1: Background & Blur ---
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 2000),
                child: Container(
                  key: ValueKey(bgData.toString()),
                  child: _buildBackground(bgData),
                ),
              ),
            ),
            
            Positioned.fill(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.68),
                ),
              ),
            ),

            // --- LAYER 2: Perfectly Spaced Content ---
            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 50), // Clears the top buttons
                  
                  // TOP ZONE: Instructional Text
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 800),
                    child: Container(
                      key: ValueKey(_isSessionComplete ? "complete" : _isBreathingIn.toString()),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.1), width: 1),
                      ),
                      child: Text(
                        _isSessionComplete 
                            ? "Session Complete" 
                            : (_isBreathingIn ? "Breathe In..." : "Breathe Out..."),
                        style: const TextStyle(
                          fontSize: 18,
                          color: Colors.white70,
                          fontWeight: FontWeight.w300,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),

                  // MIDDLE ZONE: Breathing Orb (Expanded keeps it perfectly centered)
                  Expanded(
                    child: Center(
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_controller, _pulseController]),
                        builder: (context, child) {
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              // Subtle background pulse
                              if (!_isSessionComplete)
                                Container(
                                  width: 300,
                                  height: 300,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: (_colorAnimation.value ?? Colors.white)
                                            .withValues(alpha: 0.1 * (0.5 + 0.5 * sin(_pulseController.value * pi * 2))),
                                        blurRadius: 80,
                                        spreadRadius: 20,
                                      ),
                                    ],
                                  ),
                                ),
                              
                              // The breathing orb
                              Transform.scale(
                                scale: _isSessionComplete ? 1.0 : _scaleAnimation.value,
                                child: Container(
                                  width: 250,
                                  height: 250,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: (_colorAnimation.value ?? Colors.white)
                                            .withValues(alpha: _isSessionComplete ? 0.15 : _opacityAnimation.value * 0.6),
                                        blurRadius: 50,
                                        spreadRadius: 10,
                                      ),
                                    ],
                                    gradient: RadialGradient(
                                      colors: [
                                        (_colorAnimation.value ?? Colors.white)
                                            .withValues(alpha: _isSessionComplete ? 0.05 : _opacityAnimation.value),
                                        Colors.transparent,
                                      ]
                                    ),
                                  ),
                                  child: _isSessionComplete 
                                      ? ScaleTransition(
                                          scale: Tween<double>(begin: 0.5, end: 1.0)
                                              .animate(CurvedAnimation(parent: _pulseController, curve: Curves.elasticOut)),
                                          child: const Icon(Icons.eco, size: 80, color: Colors.white),
                                        )
                                      : null,
                                ),
                              ),
                              
                              // The Progress Ring
                              SizedBox(
                                width: 280,
                                height: 280,
                                child: CircularProgressIndicator(
                                  value: progress,
                                  strokeWidth: 3,
                                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    _colorAnimation.value ?? Colors.white,
                                  ),
                                ),
                              ),
                              
                              // Timer inside orb
                              if (!_isSessionComplete)
                                Text(
                                  timeDisplay,
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w300,
                                    color: Colors.white,
                                    letterSpacing: 3,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),

                  // BOTTOM ZONE: Text Content
                  Padding(
                    padding: const EdgeInsets.fromLTRB(40, 0, 40, 40),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 1200),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: _isSessionComplete
                          ? _buildSuccessSummary(themeProvider)
                          : _buildQuoteDisplay(themeProvider),
                    ),
                  ),
                ],
              ),
            ),

            // --- LAYER 3: Interactive UI Elements ---
            Positioned(
              top: 50,
              left: 20,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 500),
                opacity: _uiVisible && !_isSessionComplete ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !_uiVisible || _isSessionComplete,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.15), width: 1),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white, size: 28),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ),
              ),
            ),
            
            if (!_isSessionComplete)
              Positioned(
                top: 50,
                right: 20,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 500),
                  opacity: _uiVisible ? 0.8 : 0.0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.15), width: 1),
                    ),
                    child: Text(
                      '${_secondsElapsed ~/ 60}m ${(_secondsElapsed % 60).toString().padLeft(2, '0')}s',
                      style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w400, letterSpacing: 0.5),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuoteDisplay(ThemeProvider themeProvider) {
    return Column(
      key: const ValueKey('quote_view'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.quote.text,
          textAlign: TextAlign.center,
          style: themeProvider.getTextStyle(fontSize: 28, fontWeight: FontWeight.w500)
              .copyWith(height: 1.5, letterSpacing: 0.3, color: Colors.white.withValues(alpha: 0.95)),
        ),
        const SizedBox(height: 24),
        Text(
          "- ${widget.quote.author} -",
          style: themeProvider.getTextStyle(fontSize: 16, color: Colors.white54)
              .copyWith(fontStyle: FontStyle.italic, letterSpacing: 1),
        ),
      ],
    );
  }

  Widget _buildSuccessSummary(ThemeProvider themeProvider) {
    return Column(
      key: const ValueKey('success_view'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          "Mindfulness Achieved",
          textAlign: TextAlign.center,
          style: themeProvider.getTextStyle(fontSize: 32, fontWeight: FontWeight.bold)
              .copyWith(letterSpacing: 0.5, color: Colors.white),
        ),
        
        const SizedBox(height: 20),
        
        Text(
          "You took a valuable moment to reset.\nCarry this peace with you into\nthe rest of your day.",
          textAlign: TextAlign.center,
          style: themeProvider.getTextStyle(fontSize: 16, color: Colors.white70)
              .copyWith(height: 1.8, letterSpacing: 0.5),
        ),
        
        const SizedBox(height: 40),
        
        GestureDetector(
          onTap: () {
            HapticFeedback.mediumImpact();
            Navigator.pop(context);
          },
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.8, end: 1.0)
                .animate(CurvedAnimation(parent: _pulseController, curve: Curves.easeOut)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withValues(alpha: 0.15),
                    Colors.white.withValues(alpha: 0.08),
                  ],
                ),
                borderRadius: BorderRadius.circular(40),
                border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 1.5),
              ),
              child: Text(
                "Return to Quotes",
                style: themeProvider.getTextStyle(fontSize: 16, fontWeight: FontWeight.w500)
                    .copyWith(letterSpacing: 0.5, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
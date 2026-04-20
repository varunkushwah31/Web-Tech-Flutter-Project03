import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/rendering.dart';
import 'dart:ui' as ui;
import 'dart:io';

import 'providers.dart';
import 'settings_screen.dart';
import 'zen_mode_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final FlutterTts _flutterTts = FlutterTts();
  final GlobalKey _globalKey = GlobalKey();
  bool _isSpeaking = false;
  
  final PageController _pageController = PageController();
  int _currentIndex = 0; // NEW: Safe tracking of the current visible quote

  @override
  void initState() {
    super.initState();
    _initTts();
  }

  void _initTts() async {
    await _flutterTts.setLanguage("en-US");
    await _flutterTts.setPitch(1.0);
    await _flutterTts.setSpeechRate(0.45);
    _flutterTts.setCompletionHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });
  }

  Future<void> _speakQuote(String text, String author) async {
    HapticFeedback.mediumImpact();
    if (_isSpeaking) {
      await _flutterTts.stop();
      setState(() => _isSpeaking = false);
    } else {
      setState(() => _isSpeaking = true);
      await _flutterTts.speak("$text... By $author");
    }
  }

  Future<void> _shareQuoteImage() async {
    HapticFeedback.heavyImpact();
    try {
      RenderRepaintBoundary boundary = _globalKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      Uint8List pngBytes = byteData!.buffer.asUint8List();

      final directory = (await getApplicationDocumentsDirectory()).path;
      File imgFile = File('$directory/daily_inspire_quote.png');
      await imgFile.writeAsBytes(pngBytes);

      // ignore: deprecated_member_use
      await Share.shareXFiles([XFile(imgFile.path)], text: 'Found this amazing quote on Daily Inspire! ✨');
    } catch (e) {
      debugPrint("Error sharing image: $e");
    }
  }

  @override
  void dispose() {
    _flutterTts.stop();
    _pageController.dispose();
    super.dispose();
  }

  Widget _buildBackground(dynamic backgroundData) {
    if (backgroundData is String) {
      return Image.network(
        backgroundData,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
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
    final quoteProvider = context.watch<QuoteProvider>();
    final themeProvider = context.watch<ThemeProvider>();
    
    if (quoteProvider.isLoading) {
      return const Scaffold(backgroundColor: Color(0xFF121212), body: Center(child: CircularProgressIndicator(color: Colors.white)));
    }

    final activeQuotesList = quoteProvider.currentSubject == 'All' 
        ? quoteProvider.subjects.expand((s) => quoteProvider.getQuotesBySubject(s)).toList() 
        : quoteProvider.getQuotesBySubject(quoteProvider.currentSubject);

    // Failsafe if the list is completely empty
    if (activeQuotesList.isEmpty) {
      return const Scaffold(backgroundColor: Color(0xFF121212), body: Center(child: Text("No quotes found.", style: TextStyle(color: Colors.white))));
    }

    // Ensure our index doesn't exceed the list bounds when changing categories
    final safeIndex = _currentIndex < activeQuotesList.length ? _currentIndex : 0;
    final visibleQuote = activeQuotesList[safeIndex];
    final bgData = themeProvider.backgrounds[themeProvider.backgroundIndex];

    return Scaffold(
      body: Stack(
        children: [
          // 1. DYNAMIC BACKGROUND
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 800),
            child: Container(
              key: ValueKey(themeProvider.backgroundIndex),
              child: _buildBackground(bgData),
            ),
          ),
          
          Container(color: Colors.black.withValues(alpha: 0.3)),

          // 2. VERTICAL SWIPE QUOTE FEED
          RepaintBoundary(
            key: _globalKey,
            child: PageView.builder(
              controller: _pageController,
              scrollDirection: Axis.vertical,
              onPageChanged: (index) {
                HapticFeedback.lightImpact();
                setState(() => _currentIndex = index); // Track index safely
                if (_isSpeaking) {
                  _flutterTts.stop();
                  setState(() => _isSpeaking = false);
                }
              },
              itemCount: activeQuotesList.length,
              itemBuilder: (context, index) {
                final currentQuote = activeQuotesList[index];
                
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 30.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.format_quote, size: 60, color: Colors.white54),
                      const SizedBox(height: 20),
                      Text(
                        currentQuote.text,
                        textAlign: TextAlign.center,
                        style: themeProvider.getTextStyle(fontSize: 28, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 30),
                      Text(
                        "- ${currentQuote.author} -",
                        style: themeProvider.getTextStyle(fontSize: 18, color: Colors.white70),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          // 3. UI OVERLAY
          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const SizedBox(width: 40),
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              Navigator.push(context, PageRouteBuilder(
                                pageBuilder: (context, animation, secondary) => ZenModeScreen(quote: visibleQuote),
                                transitionsBuilder: (context, animation, secondary, child) => FadeTransition(opacity: animation, child: child),
                              ));
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.self_improvement, color: Colors.white, size: 20),
                                  const SizedBox(width: 8),
                                  Text('Zen Mode', style: themeProvider.getTextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.settings, color: Colors.white, size: 28),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
                            },
                          ),
                        ],
                      ),
                    ),

                    SizedBox(
                      height: 50,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: quoteProvider.subjects.length,
                        itemBuilder: (context, index) {
                          final subject = quoteProvider.subjects[index];
                          final isSelected = subject == quoteProvider.currentSubject;
                          
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.mediumImpact(); 
                              quoteProvider.setSubject(subject);
                              setState(() => _currentIndex = 0); // Reset tracking index safely
                              if (_pageController.hasClients) {
                                _pageController.jumpToPage(0);
                              }
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 300),
                              margin: const EdgeInsets.only(right: 12),
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected ? Colors.white : Colors.black.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                subject,
                                style: themeProvider.getTextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isSelected ? Colors.black : Colors.white,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),

                Padding(
                  padding: const EdgeInsets.only(bottom: 20.0, left: 20, right: 20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20)],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          icon: Icon(
                            _isSpeaking ? Icons.volume_up : Icons.volume_up_outlined,
                            color: _isSpeaking ? Colors.deepOrangeAccent : Colors.white,
                            size: 28,
                          ),
                          onPressed: () => _speakQuote(visibleQuote.text, visibleQuote.author),
                        ),
                        
                        IconButton(
                          icon: Icon(
                            quoteProvider.isFavorite(visibleQuote.id) ? Icons.favorite : Icons.favorite_border,
                            color: quoteProvider.isFavorite(visibleQuote.id) ? Colors.pinkAccent : Colors.white,
                            size: 32,
                          ),
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            Future.delayed(const Duration(milliseconds: 100), () => HapticFeedback.lightImpact());
                            quoteProvider.toggleFavorite(visibleQuote.id);
                            setState(() {}); 
                          },
                        ),

                        IconButton(
                          icon: const Icon(Icons.ios_share, color: Colors.white, size: 28),
                          onPressed: _shareQuoteImage,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
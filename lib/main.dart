import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'dart:io';
import 'dart:async';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await Hive.initFlutter();
  await Hive.openBox('favoritesBox');
  await Hive.openBox('settingsBox');
  await Hive.openBox('quotesCacheBox'); // New box for offline API caching

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => QuoteProvider()),
        ChangeNotifierProvider(create: (context) => ThemeProvider()),
      ],
      child: const DailyQuotesApp(),
    ),
  );
}

class DailyQuotesApp extends StatelessWidget {
  const DailyQuotesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Daily Quotes',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212),
      ),
      initialRoute: '/',
      onGenerateRoute: (settings) {
        if (settings.name == '/') return MaterialPageRoute(builder: (_) => const HomeScreen());
        if (settings.name == '/subject') {
          final subject = settings.arguments as String;
          return MaterialPageRoute(builder: (_) => SubjectScreen(subject: subject));
        }
        return null;
      },
    );
  }
}

// --- DATA MODEL ---
class Quote {
  final String id;
  final String text;
  final String author;
  final String subject;

  Quote({required this.id, required this.text, required this.author, required this.subject});

  // Convert to map for Hive storage
  Map<String, dynamic> toMap() => {'id': id, 'text': text, 'author': author, 'subject': subject};
  
  // Create from Hive map
  factory Quote.fromMap(Map<dynamic, dynamic> map) {
    return Quote(id: map['id'], text: map['text'], author: map['author'], subject: map['subject']);
  }
}

// --- QUOTE LOGIC (API + ADVANCED CLASSIFIER + CACHE) ---
class QuoteProvider extends ChangeNotifier {
  final Box _favoritesBox = Hive.box('favoritesBox');
  final Box _cacheBox = Hive.box('quotesCacheBox');
  
  List<Quote> _allQuotes = [];
  Quote? _currentQuote;
  String _currentSubject = 'All';
  bool _isLoading = true;

  // The Expanded Categories List
  final List<String> _availableSubjects = [
    'Motivation', 'Success', 'Wisdom', 'Discipline', 
    'Love', 'Leadership', 'Happiness', 'Life'
  ];

  QuoteProvider() {
    _initializeQuotes();
  }

  bool get isLoading => _isLoading;
  Quote? get currentQuote => _currentQuote;
  String get currentSubject => _currentSubject;
  List<String> get subjects => ['All', ..._availableSubjects];
  List<Quote> get favoriteQuotes => _allQuotes.where((q) => _favoritesBox.containsKey(q.id)).toList();

  Future<void> _initializeQuotes() async {
    // 1. Try to load from local cache first for instant UI rendering
    if (_cacheBox.containsKey('cached_quotes')) {
      final List<dynamic> cachedData = _cacheBox.get('cached_quotes');
      _allQuotes = cachedData.map((e) => Quote.fromMap(e)).toList();
      _generateRandomQuote();
      _isLoading = false;
      notifyListeners();
    }

    // 2. Fetch fresh quotes from API in the background
    try {
      final response = await http.get(Uri.parse('https://dummyjson.com/quotes?limit=150'));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final List<dynamic> quotesData = data['quotes'];
        
        _allQuotes = quotesData.map((q) {
          // Pass the raw quote text into our Advanced Smart Classifier
          final accurateSubject = _categorizeQuote(q['quote']);
          return Quote(
            id: q['id'].toString(),
            text: q['quote'],
            author: q['author'],
            subject: accurateSubject,
          );
        }).toList();

        // Save intelligently categorized data to local cache
        _cacheBox.put('cached_quotes', _allQuotes.map((q) => q.toMap()).toList());
        
        if (_currentQuote == null) _generateRandomQuote();
      }
    } catch (e) {
      debugPrint("Offline mode: Using cached quotes.");
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // --- ADVANCED ON-DEVICE TEXT CLASSIFIER ---
  String _categorizeQuote(String text) {
    final lowerText = text.toLowerCase();

    // Expanded Semantic Dictionary
    final Map<String, List<String>> keywordMap = {
      'Success': ['success', 'win', 'goal', 'achieve', 'great', 'dream', 'victory', 'money', 'business', 'wealth', 'career', 'prosper'],
      'Discipline': ['discipline', 'hard', 'work', 'focus', 'effort', 'pain', 'control', 'habit', 'fail', 'try', 'persist', 'endure', 'train', 'routine'],
      'Wisdom': ['wise', 'know', 'learn', 'mind', 'truth', 'time', 'understand', 'soul', 'god', 'philosophy', 'think', 'thought', 'reason', 'knowledge'],
      'Motivation': ['courage', 'action', 'believe', 'never', 'start', 'do', 'inspire', 'strength', 'heart', 'hope', 'brave', 'fear', 'dare'],
      'Love': ['love', 'heart', 'care', 'romance', 'kiss', 'passion', 'relationship', 'together', 'friend', 'compassion', 'kind', 'forgive'],
      'Leadership': ['lead', 'leader', 'guide', 'team', 'influence', 'example', 'follow', 'power', 'authority', 'vision', 'management', 'serve'],
      'Happiness': ['happy', 'joy', 'smile', 'laugh', 'glad', 'peace', 'content', 'delight', 'cheerful', 'grateful', 'bless', 'beautiful'],
    };

    // Initialize scores for all available subjects
    Map<String, int> scores = {
      for (var subject in _availableSubjects) subject: 0
    };

    // Scan the quote for keywords and assign points
    for (var category in keywordMap.keys) {
      for (var word in keywordMap[category]!) {
        // Use regex boundaries to avoid false positives (e.g., matching "in" with "win")
        final regExp = RegExp(r'\b' + word + r'\b');
        if (regExp.hasMatch(lowerText)) {
          scores[category] = scores[category]! + 1;
        }
      }
    }

    // Find the category with the highest score
    // Graceful Fallback: If score is 0, it belongs in "Life"
    String bestCategory = 'Life'; 
    int maxScore = 0;

    scores.forEach((key, value) {
      if (value > maxScore) {
        maxScore = value;
        bestCategory = key;
      }
    });

    return bestCategory;
  }
  // ----------------------------------------

  void setSubject(String subject) {
    _currentSubject = subject;
    _generateRandomQuote();
  }

  void refreshQuote() => _generateRandomQuote();

  void _generateRandomQuote() {
    if (_allQuotes.isEmpty) return;
    List<Quote> filtered = _currentSubject == 'All' 
        ? _allQuotes 
        : _allQuotes.where((q) => q.subject == _currentSubject).toList();
    
    // Safety check: if a category is completely empty, fallback to 'All'
    if (filtered.isEmpty) {
      filtered = _allQuotes;
    }
    
    _currentQuote = filtered[Random().nextInt(filtered.length)];
    notifyListeners();
  }

  bool isFavorite(String id) => _favoritesBox.containsKey(id);

  void toggleFavorite(String id) {
    if (isFavorite(id)) {
      _favoritesBox.delete(id);
    } else {
      _favoritesBox.put(id, true);
    }
    notifyListeners();
  }

  List<Quote> getQuotesBySubject(String subject) {
    return _allQuotes.where((q) => q.subject == subject).toList();
  }
}

// --- THEME LOGIC ---
class ThemeProvider extends ChangeNotifier {
  final Box _settingsBox = Hive.box('settingsBox');

  String get fontFamily => _settingsBox.get('fontFamily', defaultValue: 'Poppins');
  int get backgroundIndex => _settingsBox.get('backgroundIndex', defaultValue: 0);

  final List<String> availableFonts = ['Poppins', 'Lora', 'Oswald', 'Playfair Display'];
  
  // Mix of gradients and stunning Unsplash images
  final List<dynamic> backgrounds = [
    [const Color(0xFF1E1E1E), const Color(0xFF121212)], // Dark Mode
    'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?q=80&w=1000&auto=format&fit=crop', // Ocean Beach
    [const Color(0xFFED213A), const Color(0xFF93291E)], // Crimson
    'https://images.unsplash.com/photo-1464822759023-fed622ff2c3b?q=80&w=1000&auto=format&fit=crop', // Mountains
    'https://images.unsplash.com/photo-1534081333815-ae5019106622?q=80&w=1000&auto=format&fit=crop', // Abstract Dark Rain
    [const Color(0xFF0F2027), const Color(0xFF203A43)], // Midnight
  ];

  void setFontFamily(String font) {
    _settingsBox.put('fontFamily', font);
    notifyListeners();
  }

  void setBackground(int index) {
    _settingsBox.put('backgroundIndex', index);
    notifyListeners();
  }

  TextStyle getTextStyle({double fontSize = 16, FontWeight fontWeight = FontWeight.normal, Color color = Colors.white}) {
    switch (fontFamily) {
      case 'Lora': return GoogleFonts.lora(fontSize: fontSize, fontWeight: fontWeight, color: color);
      case 'Oswald': return GoogleFonts.oswald(fontSize: fontSize, fontWeight: fontWeight, color: color);
      case 'Playfair Display': return GoogleFonts.playfairDisplay(fontSize: fontSize, fontWeight: fontWeight, color: color);
      default: return GoogleFonts.poppins(fontSize: fontSize, fontWeight: fontWeight, color: color);
    }
  }
}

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

class SubjectScreen extends StatelessWidget {
  final String subject;
  const SubjectScreen({super.key, required this.subject});

  @override
  Widget build(BuildContext context) {
    final quoteProvider = context.read<QuoteProvider>();
    final themeProvider = context.watch<ThemeProvider>();
    final quotes = quoteProvider.getQuotesBySubject(subject);

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: themeProvider.backgrounds[themeProvider.backgroundIndex],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pop(context)),
              Padding(
                padding: const EdgeInsets.all(24.0),
                child: Hero(
                  tag: 'subject_tag_$subject',
                  child: Material(
                    color: Colors.transparent,
                    child: Text(subject, style: themeProvider.getTextStyle(fontSize: 40, fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: quotes.length,
                  itemBuilder: (context, index) {
                    final q = quotes[index];
                    return Card(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(20),
                        title: Text('"${q.text}"', style: themeProvider.getTextStyle(fontSize: 18)),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text("- ${q.author}", style: themeProvider.getTextStyle(color: Colors.white70)),
                        ),
                      ),
                    );
                  },
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: Text('Customize', style: themeProvider.getTextStyle(fontSize: 20)), 
        backgroundColor: Colors.transparent, 
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Typography', style: themeProvider.getTextStyle(fontSize: 18, color: Colors.grey)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: themeProvider.availableFonts.map((font) {
              final isSelected = themeProvider.fontFamily == font;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  themeProvider.setFontFamily(font);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.deepOrangeAccent : Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: isSelected ? Colors.deepOrangeAccent : Colors.transparent),
                  ),
                  child: Text(font, style: TextStyle(fontFamily: font, fontSize: 16, color: Colors.white)),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 40),
          Text('Backgrounds', style: themeProvider.getTextStyle(fontSize: 18, color: Colors.grey)),
          const SizedBox(height: 16),
          SizedBox(
            height: 100,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: themeProvider.backgrounds.length,
              itemBuilder: (context, index) {
                final isSelected = themeProvider.backgroundIndex == index;
                final bgData = themeProvider.backgrounds[index];
                
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    themeProvider.setBackground(index);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    margin: const EdgeInsets.only(right: 16),
                    width: 100,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: isSelected ? Colors.white : Colors.transparent, width: 3),
                      // If it's a gradient, apply it here
                      gradient: bgData is List<Color> 
                          ? LinearGradient(colors: bgData) 
                          : null,
                      // If it's an image string, apply it here
                      image: bgData is String 
                          ? DecorationImage(image: NetworkImage(bgData), fit: BoxFit.cover)
                          : null,
                    ),
                  ),
                );
              },
            ),
          )
        ],
      ),
    );
  }
}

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
                filter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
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
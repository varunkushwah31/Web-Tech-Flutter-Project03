import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math';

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
// --- THEME LOGIC (UPGRADED WITH CINEMATIC IMAGES) ---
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
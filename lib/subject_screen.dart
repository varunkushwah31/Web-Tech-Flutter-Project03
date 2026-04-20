import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers.dart';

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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'providers.dart';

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
# Suppress MLKit optional language recognizers warnings
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
-dontwarn com.google.mlkit.**
-keep class com.google.mlkit.** { *; }

# Flutter general rules
-dontwarn javax.annotation.**
-dontwarn org.checkerframework.**

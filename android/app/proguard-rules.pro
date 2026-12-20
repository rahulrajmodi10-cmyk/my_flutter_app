# google_mlkit_text_recognition references optional script-specific ML Kit
# recognizers via compileOnly dependencies (Chinese, Devanagari, Japanese,
# Korean). The app uses Latin text recognition only, so suppress R8's missing
# class errors for those optional modules.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

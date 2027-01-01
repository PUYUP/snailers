# What R8 may not touch in a release build; Flutter's own plugin adds this file by itself.

# The reader of handwriting: R8 takes a flag in it for always true, and it stops as soon as it's
# asked anything ("Setting the seed on the shared Random object is not permitted"). Only to be seen
# in a release build: try one on a device after every new version of it.
-keep class com.google.mlkit.vision.digitalink.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_digital_ink.** { *; }

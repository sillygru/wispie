/// Pure functions for mapping one progress value onto layout. A gesture-driven
/// surface keeps one mutable number and derives everything else through these.
library;

/// Clamps to the 0..1 interval.
double clamp01(double value) => value < 0 ? 0 : (value > 1 ? 1 : value);

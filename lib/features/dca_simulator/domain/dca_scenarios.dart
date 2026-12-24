const dcaMonthCount = 12;

/// The SOL price for which the paths below were written.
const dcaPathBasePrice = 57.98;

/// Assumed price paths, one price for each of the twelve DCA days.
enum DcaScenario {
  a('A', 'Giảm sâu rồi phục hồi', [
    55, 45, 32, 32, 40, 60, 85, 70, 48, 62, 90, 120, //
  ]),
  b('B', 'Bull market', [
    65, 80, 62, 95, 115, 85, 130, 105, 160, 125, 180, 200, //
  ]),
  c('C', 'Sideway', [
    65, 50, 70, 45, 60, 80, 55, 42, 65, 50, 75, 58, //
  ]),
  d('D', 'Bull trap', [
    75, 100, 130, 150, 120, 90, 65, 48, 35, 30, 45, 60, //
  ]),
  e('E', 'Bear market', [
    54, 49, 44, 39, 35, 31, 28, 25, 22, 20, 18, 16, //
  ]);

  const DcaScenario(this.letter, this.title, this.basePrices);

  final String letter;
  final String title;
  final List<double> basePrices;

  /// The path moved to [livePrice], in cents, with [typed] prices as typed.
  List<double> prices(double livePrice, [Map<int, double> typed = const {}]) =>
      [
        for (final (month, base) in basePrices.indexed)
          typed[month] ??
              (base * livePrice / dcaPathBasePrice * 100).round().clamp(
                    1,
                    double.infinity,
                  ) /
                  100,
      ];
}

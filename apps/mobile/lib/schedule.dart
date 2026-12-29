// Horario de seguimiento que calcula el servidor (app_my_schedule): ventanas UTC
// con feriados, ausencias y horas extra ya aplicados. La app solo consulta.
class Schedule {
  const Schedule({required this.assigned, required this.windows, required this.fetchedAt});

  /// Sin horario asignado (o nunca descargado): se sigue siempre. Misma regla para todos.
  static final none = Schedule(assigned: false, windows: const [], fetchedAt: DateTime.utc(1970));

  final bool assigned;
  final List<(DateTime, DateTime)> windows;
  final DateTime fetchedAt;

  factory Schedule.fromJson(Map<String, dynamic> j) => Schedule(
        assigned: j['assigned'] == true,
        windows: [
          for (final w in (j['windows'] as List? ?? const []))
            (DateTime.parse((w as List)[0] as String).toUtc(), DateTime.parse(w[1] as String).toUtc()),
        ],
        fetchedAt: DateTime.tryParse(j['fetched_at'] as String? ?? '')?.toUtc() ?? DateTime.now().toUtc(),
      );

  Map<String, dynamic> toJson() => {
        'assigned': assigned,
        'windows': [for (final w in windows) [w.$1.toIso8601String(), w.$2.toIso8601String()]],
        'fetched_at': fetchedAt.toIso8601String(),
      };

  /// ¿Hay que seguir ahora? Si las ventanas descargadas ya no cubren `now`
  /// (más de 7 días sin red), ante la duda se sigue.
  bool active(DateTime now) {
    if (!assigned || now.isAfter(fetchedAt.add(const Duration(days: 7)))) return true;
    return windows.any((w) => !now.isBefore(w.$1) && now.isBefore(w.$2));
  }

  /// Próximo cambio (inicio o fin de ventana) después de `now`, para la UI.
  DateTime? nextChange(DateTime now) {
    if (!assigned) return null;
    for (final w in windows) {
      if (now.isBefore(w.$1)) return w.$1;
      if (now.isBefore(w.$2)) return w.$2;
    }
    return null;
  }
}

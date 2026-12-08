import 'irrigation_notification.dart';

/// Qué significa una falla y qué hacer (pantalla "Detalle de alerta", HU-12).
/// Es el catálogo de fallas del Sprint 9: tipo, severidad y recomendación.
class AlertInfo {
  final String name;
  final String whatHappened;
  final List<String> steps;
  const AlertInfo(this.name, this.whatHappened, this.steps);
}

class AlertCatalog {
  /// Información de una falla, o null si el aviso no es una falla.
  static AlertInfo? of(NotificationKind kind) {
    switch (kind) {
      case NotificationKind.fail:
        return const AlertInfo(
          'Válvula atascada o desconectada',
          'La válvula no respondió al encenderla (no hay corriente en la bobina). '
              'La zona se apagó por seguridad para no dejar el agua abierta.',
          [
            'Revisa que el cable de la válvula esté bien conectado al relé.',
            'Confirma que la válvula no esté atascada o con basura en el diafragma.',
            'Prueba la zona con un riego manual corto desde el Dashboard.',
          ],
        );
      case NotificationKind.sensor:
        return const AlertInfo(
          'Sensor de humedad sin lectura',
          'El sensor del suelo no dio una lectura válida. El riego se ejecutó según '
              'lo programado (sin ajustarlo a la humedad).',
          [
            'Revisa la conexión del sensor de la zona (cable de señal y alimentación).',
            'Limpia el sensor y verifica que esté enterrado en el suelo.',
            'Mientras no se corrija, el riego inteligente de esa zona no puede ajustar el riego.',
          ],
        );
      case NotificationKind.rainSensor:
        return const AlertInfo(
          'Sensor de lluvia sin lectura',
          'El sensor de lluvia no dio una lectura válida. Los riegos siguen la programación '
              'y la humedad, pero no se posponen por lluvia.',
          [
            'Revisa la conexión del sensor y su resistencia de 10 kΩ a tierra.',
            'Verifica que el sensor esté seco y limpio.',
            'Si no tienes sensor de lluvia, desactívalo en el firmware (RAIN_SENSOR_ENABLED).',
          ],
        );
      case NotificationKind.offline:
        return const AlertInfo(
          'Programador sin conexión',
          'El programador dejó de reportarse hace más de 10 minutos. Los riegos '
              'programados siguen ejecutándose con su reloj interno, aunque no haya '
              'Internet ni la app.',
          [
            'Revisa que el programador tenga energía y que el router esté encendido.',
            'Acércate al programador y confirma que se conecte al Wi-Fi.',
            'Cuando vuelva la conexión se sincroniza el historial guardado y recibirás un aviso.',
          ],
        );
      default:
        return null;
    }
  }

  /// Etiqueta de la severidad.
  static String levelLabel(AlertLevel level) {
    switch (level) {
      case AlertLevel.critical:
        return 'Crítica';
      case AlertLevel.warning:
        return 'Advertencia';
      case AlertLevel.info:
        return 'Informativa';
    }
  }
}

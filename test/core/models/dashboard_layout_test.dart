import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/models/dashboard_layout.dart';

void main() {
  group('DashboardWidgetType.preview3d', () {
    test('round-trips through its persisted id', () {
      expect(
        DashboardWidgetType.fromId('preview3d'),
        DashboardWidgetType.preview3d,
      );
      expect(
        const DashboardWidgetConfig(type: DashboardWidgetType.preview3d)
            .toJson()['type'],
        'preview3d',
      );
    });

    test('defaults: visible in print mode, present in prepare mode', () {
      final defaults = DashboardLayout.defaults();

      final printConfig = defaults.printWidgets.firstWhere(
        (w) => w.type == DashboardWidgetType.preview3d,
      );
      expect(printConfig.visible, isTrue);

      expect(
        defaults.prepareWidgets.any(
          (w) => w.type == DashboardWidgetType.preview3d,
        ),
        isTrue,
      );
    });

    test('legacy layouts without preview3d gain it without losing entries',
        () {
      final layout = DashboardLayout.fromJson({
        'prepareWidgets': [
          {'type': 'job_status', 'visible': true, 'compact': false},
        ],
        'printWidgets': [
          {'type': 'job_status', 'visible': true, 'compact': false},
          {'type': 'webcam', 'visible': false, 'compact': true},
        ],
      });

      expect(
        layout.printWidgets.any(
          (w) => w.type == DashboardWidgetType.preview3d,
        ),
        isTrue,
      );
      expect(
        layout.prepareWidgets.any(
          (w) => w.type == DashboardWidgetType.preview3d,
        ),
        isTrue,
      );
      // Les entrées existantes et leur visibilité sont préservées.
      expect(layout.printWidgets.first.type, DashboardWidgetType.jobStatus);
      expect(
        layout.printWidgets
            .firstWhere((w) => w.type == DashboardWidgetType.webcam)
            .visible,
        isFalse,
      );
      expect(
        layout.printWidgets
            .firstWhere((w) => w.type == DashboardWidgetType.webcam)
            .compact,
        isTrue,
      );
    });
  });
}

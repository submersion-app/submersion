import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_usage_repository.dart';

final equipmentUsageRepositoryProvider = Provider<EquipmentUsageRepository>(
  (ref) => EquipmentUsageRepository(),
);

import 'package:flutter/material.dart';
import 'package:lifelog/module/module_definition.dart';
import 'package:lifelog/module/module_catalog.dart';

/// Health as in the defaults, but with the additional type „vaccination_card“.
/// Plus sport with the type „training“. This makes it possible to check
/// that types really come from the catalog and only apply in their module.
ModuleCatalog testCatalog() {
  final health = defaultModules.first;
  return ModuleCatalog([
    ModuleDefinition(
      id: health.id,
      label: health.label,
      description: health.description,
      icon: health.icon,
      color: health.color,
      active: true,
      types: [
        ...health.types,
        TypeDefinition(
          id: 'vaccination_card',
          label: (_) => 'Impfpass',
          icon: Icons.vaccines_outlined,
        ),
      ],
    ),
    ModuleDefinition(
      id: 'sport',
      label: (_) => 'Sport',
      description: (_) => '',
      icon: Icons.directions_run,
      color: Colors.blue,
      active: false,
      types: [
        TypeDefinition(
          id: 'training',
          label: (_) => 'Training',
          icon: Icons.fitness_center,
        ),
      ],
    ),
  ]);
}

import 'package:flutter/material.dart';

class FolderIconOption {
  final String name;
  final IconData icon;
  final String label;

  const FolderIconOption(this.name, this.icon, this.label);
}

const List<FolderIconOption> luminaFolderIcons = [
  FolderIconOption('description', Icons.description_rounded, 'Document'),
  FolderIconOption('groups', Icons.groups_rounded, 'Group'),
  FolderIconOption('person', Icons.person_rounded, 'Portrait'),
  FolderIconOption('landscape', Icons.landscape_rounded, 'Scenery'),
  FolderIconOption('auto_awesome', Icons.auto_awesome_rounded, 'Wallpaper'),
  FolderIconOption('pets', Icons.pets_rounded, 'Pets'),
  FolderIconOption('restaurant', Icons.restaurant_rounded, 'Food'),
  FolderIconOption('directions_car', Icons.directions_car_rounded, 'Vehicles'),
  FolderIconOption('apartment', Icons.apartment_rounded, 'City'),
  FolderIconOption('receipt_long', Icons.receipt_long_rounded, 'Receipts'),
  FolderIconOption('flight', Icons.flight_takeoff_rounded, 'Travel'),
  FolderIconOption('palette', Icons.palette_rounded, 'Art'),
  FolderIconOption('star', Icons.star_rounded, 'Special'),
];

const List<int> luminaFolderColors = [
  0xFFE8C58E, // Champagne Gold
  0xFF9B8CFF, // Prism Violet
  0xFF7AD7F0, // Prism Cyan
  0xFF3FD99B, // Emerald
  0xFFF48FB1, // Rose
  0xFFFFB774, // Amber
  0xFF81A8FF, // Cobalt
  0xFFF46B78, // Coral
];

IconData iconForFolder(String iconName) {
  for (final opt in luminaFolderIcons) {
    if (opt.name == iconName) return opt.icon;
  }
  return Icons.folder_special_rounded;
}

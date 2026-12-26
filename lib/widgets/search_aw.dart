import 'package:flutter/material.dart';
import 'inputs.dart';

/// Compact search box used in headers; opens nothing heavy for now.
class SearchAnchorBox extends StatelessWidget {
  const SearchAnchorBox({super.key, this.onTap});
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return WtSearchField(hint: 'Search', onChanged: (_) {});
  }
}

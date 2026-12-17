import 'package:flutter/material.dart';

Future<bool> confirmContentRemoval(BuildContext context,
        {required String title,
        required String detail,
        required String action}) async =>
    await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('$action "$title"?'),
              content: Text(detail),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(action)),
              ],
            )) ??
    false;

Future<bool> offerContentArchive(BuildContext context,
        {required String reason, required bool canArchive}) async =>
    await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Unable to delete'),
              content: Text(reason),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Close')),
                if (canArchive)
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Archive')),
              ],
            )) ??
    false;

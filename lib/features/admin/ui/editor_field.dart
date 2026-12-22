import 'package:flutter/material.dart';

/// 글자 입력 칸 하나. [fieldKey]가 같으면 다시 그려도 입력 중인 글자를 유지해요.
Widget editorField(
  String fieldKey,
  String label,
  String initial,
  ValueChanged<String> onChanged, {
  int maxLines = 1,
  String? hint,
  TextInputType? keyboard,
  int? maxLength,
  bool showCounter = false,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: ValueKey(fieldKey),
      initialValue: initial,
      onChanged: onChanged,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: maxLines > 1 ? TextInputType.multiline : keyboard,
      maxLength: maxLength,
      // 글자 수는 긴 글(기록요령)만 보여 줘요
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        counterText: showCounter ? null : '',
      ),
    ),
  );
}

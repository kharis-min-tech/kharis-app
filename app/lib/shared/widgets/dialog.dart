import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class DialogUtil {
  static void showLoadingDialog(BuildContext context, {String? text}) {
    showGeneralDialog(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 200),
      context: context,
      pageBuilder: (_, _, _) {
        return Material(
          type: MaterialType.transparency,
          child: Center(
            child: SizedBox(
              height: 50.h,
              width: 50.w,
              child: CircularProgressIndicator.adaptive(),
            ),
          ),
        );
      },
      transitionBuilder: (_, anim, _, child) {
        return SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: const Offset(0, 0),
          ).animate(anim),
          child: child,
        );
      },
    );
  }

  static void dismissLoadingDialog(BuildContext context) {
    // Navigator.of(context).maybePop();
    // Navigator.canPop(context);
    Navigator.pop(context);
  }

  static void dismissWithNavigationService() {
    // getIt<NavigationService>().back();
  }
}

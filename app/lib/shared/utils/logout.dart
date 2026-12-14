import 'package:kharis_app/core/configs/app_startup.dart';
import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/storage.dart';

class LogoutUtil {
  static void logoutUser() async {
    // await getIt
    //     .get<SignInCubit>()
    //     .removeDeviceToken(userId: getIt.get<User>().sId!);
    clearUserData();
    //Fix for clearing wallet setup.
    getIt.unregister<User>();
  }

  static void sessionTimeOut() {
    clearUserData();
    if (getIt.isRegistered<User>()) getIt.unregister<User>();
  }

  static void logOutToSignIn() {
    clearUserData();
    if (getIt.isRegistered<User>()) getIt.unregister<User>();
  }

  static void clearUserData() {
    if (getIt.isRegistered<User>()) {
      // getIt<SettingsCubit>().removeDeviceToken(getIt<User>().id);
    }
    LocalStorageUtils.delete(AppConstants.userObject);
    LocalStorageUtils.delete(AppConstants.userToken);
    UserTokenManager.deleteAccessToken();
  }
}

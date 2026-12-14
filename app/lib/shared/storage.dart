import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/models/base.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalStorageUtils<M extends BaseModel> {
  static void write(String key, String value) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    prefs.setString(key, value);
  }

  static Future<String?> read(String key) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  static Future<bool> delete(String key) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.remove(key);
  }

  static void saveList<T extends BaseModel>(String key, T value) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    var data = json.encode(value.toJson());
    var list = await readList(key) ?? [];

    prefs.setStringList(key, [...list, data]);
  }

  static Future<List<String>?> readList(String key) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(key);
  }

  static void saveObject<T extends BaseModel>(String key, T value) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    var data = json.encode(value.toJson());
    prefs.setString(key, data);
  }

  static Future<dynamic> readObject<T extends BaseModel>(String key) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    var prefData = prefs.getString(key);
    if (prefData != null) {
      var data = json.decode(prefData);
      return data;
    }
    return null;
  }

  static Future<dynamic> readListObject<T extends BaseModel>(String key) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    var prefData = prefs.getStringList(key);
    if (prefData != null) {
      var data = prefData.map((e) => json.decode(e)).toList();
      return data;
    }
    return null;
  }
}

class UserTokenManager {
  static var storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static Future<String?> getAccessToken() async {
    var token = await storage.read(key: AppConstants.userToken);
    return token;
  }

  static Future<void> deleteAccessToken() async {
    await storage.delete(key: AppConstants.userToken);
  }

  static Future<String> insertAccessToken(String token) async {
    await storage.write(key: AppConstants.userToken, value: token);
    return token;
  }

  //Verification Token

  static Future<String?> getVerificationToken() async {
    var token = await storage.read(key: AppConstants.verificationToken);
    return token;
  }

  static Future<void> deleteVerificationToken() async {
    await storage.delete(key: AppConstants.verificationToken);
  }

  static Future<String> insertVerificationToken(String token) async {
    await storage.write(key: AppConstants.verificationToken, value: token);
    return token;
  }
}

ValueNotifier<String?> tikTokAuthCode = ValueNotifier(null);

import 'dart:convert';

class ServerProfile {
  const ServerProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.username,
    required this.password,
    this.entrance = '',
    this.allowSelfSignedCert = true,
    this.token,
    this.lastEnvName,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final String password;
  final String entrance;
  final bool allowSelfSignedCert;
  final String? token;
  final String? lastEnvName;

  String get normalizedBaseUrl {
    var url = baseUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  String get normalizedEntrance {
    var path = entrance.trim();
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  String get hostForLinks {
    final uri = Uri.tryParse(normalizedBaseUrl);
    if (uri != null && uri.host.isNotEmpty) {
      return uri.host;
    }
    return '127.0.0.1';
  }

  ServerProfile copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? username,
    String? password,
    String? entrance,
    bool? allowSelfSignedCert,
    String? token,
    bool clearToken = false,
    String? lastEnvName,
  }) {
    return ServerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      entrance: entrance ?? this.entrance,
      allowSelfSignedCert: allowSelfSignedCert ?? this.allowSelfSignedCert,
      token: clearToken ? null : (token ?? this.token),
      lastEnvName: lastEnvName ?? this.lastEnvName,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'baseUrl': baseUrl,
      'username': username,
      'password': password,
      'entrance': entrance,
      'allowSelfSignedCert': allowSelfSignedCert,
      'token': token,
      'lastEnvName': lastEnvName,
    };
  }

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    return ServerProfile(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      baseUrl: json['baseUrl']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      password: json['password']?.toString() ?? '',
      entrance: json['entrance']?.toString() ?? '',
      allowSelfSignedCert: json['allowSelfSignedCert'] as bool? ?? true,
      token: json['token']?.toString(),
      lastEnvName: json['lastEnvName']?.toString(),
    );
  }

  static String encodeList(List<ServerProfile> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<ServerProfile> decodeList(String raw) {
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(ServerProfile.fromJson)
        .toList();
  }
}

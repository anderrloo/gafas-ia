import Foundation
import Security

/// Guarda la clave de Gemini cifrada en el llavero del iPhone.
/// No está en el código, así que no aparece en GitHub.
enum Llavero {
  private static let base: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "gafas-ia",
    kSecAttrAccount as String: "gemini",
  ]

  static var clave: String? {
    var consulta = base
    consulta[kSecReturnData as String] = true
    var resultado: AnyObject?
    guard SecItemCopyMatching(consulta as CFDictionary, &resultado) == errSecSuccess,
      let datos = resultado as? Data
    else { return nil }
    return String(data: datos, encoding: .utf8)
  }

  /// Guarda la clave. Con `nil` la borra.
  static func guardar(_ clave: String?) -> Bool {
    SecItemDelete(base as CFDictionary)
    guard let clave else { return true }
    var nueva = base
    nueva[kSecValueData as String] = Data(clave.utf8)
    nueva[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(nueva as CFDictionary, nil) == errSecSuccess
  }
}

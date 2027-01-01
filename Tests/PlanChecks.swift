import Foundation
import Security

@MainActor
func checkChatGPTPlan() throws {
    func rejects(_ check: () throws -> Void) {
        do { try check(); fatalError("Accepted an invalid ChatGPT connection") } catch {}
    }
    let attempt = PlanAttempt(client: nil)
    let link = try attempt.authorization(host: "urn:uuid:" + UUID().uuidString, redirect: "http://127.0.0.1:12345/auth/callback")
    let query = URLComponents(url: link, resolvingAgainstBaseURL: false)!.queryItems!
    assert(link.host == "auth.openai.com" && !link.absoluteString.contains(attempt.verifier))
    assert(query.contains(URLQueryItem(name: "agent_name_hint", value: "AxisZero OS")))
    let target = "/auth/callback?code=sample&state=\(attempt.state)"
    let issued = try attempt.callback(target + "&client_id=client")
    assert(issued.client == "client" && issued.code == "sample")
    rejects { _ = try attempt.callback(target) }
    rejects { _ = try attempt.callback(target + "&client_id=dynamic_agent_client") }
    rejects { _ = try attempt.callback(target + "&state=fake&client_id=client") }
    let retry = PlanAttempt(client: "client")
    rejects { _ = try retry.callback(target) }
    let returning = "/auth/callback?state=\(retry.state)&code=sample"
    rejects { _ = try retry.callback(returning + "&client_id=other") }
    rejects { _ = try retry.callback(returning + "&error=access_denied") }
    let reused = try retry.callback(returning)
    assert(reused.client == issued.client)
    let token = PlanTokens(access_token: "fake", refresh_token: "test", scope: "openid", token_type: "Bearer", expires_in: 60, id_token: nil)
    rejects { _ = try token.validated() }
    let catalog = Data(#"{"models":[{"slug":"hidden","visibility":"hide"},{"slug":"example","visibility":"list"}]}"#.utf8)
    let model = try ChatGPTPlan.selectModel(catalog)
    assert(model == "example")
    rejects { _ = try ChatGPTPlan.selectModel(Data(#"{"models":[]}"#.utf8)) }

    // Generate a disposable signing identity in memory. Never open the browser, Keychain or network here.
    let params = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048] as CFDictionary
    let key = SecKeyCreateRandomKey(params, nil)!
    let der = SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil)! as Data
    // PKCS #1 public key, 2048-bit modulus and standard public exponent.
    assert(der.count == 270 && der.suffix(5) == Data([2, 3, 1, 0, 1]))
    func encoded(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    let keys = try JSONSerialization.data(withJSONObject: ["keys":[
        ["kid":"sample", "kty":"RSA", "n":encoded(der.subdata(in: 9..<265)), "e":"AQAB"]
    ]])
    let header = encoded(Data(#"{"alg":"RS256","kid":"sample"}"#.utf8))
    let claims: [String:Any] = ["iss":PlanAttempt.auth, "sub":"sample", "aud":"client", "nonce":attempt.nonce,
                                "exp":Date().timeIntervalSince1970 + 120]
    let body = try encoded(JSONSerialization.data(withJSONObject: claims))
    let message = header + "." + body
    let signature = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data(message.utf8) as CFData, nil)! as Data
    let jwt = message + "." + encoded(signature)
    let identity = try attempt.identity(jwt, client: "client", keys: keys)
    assert(identity.subject == "sample")
    rejects { _ = try attempt.identity(jwt, client: "other", keys: keys) }
    rejects { _ = try retry.identity(jwt, client: "client", keys: keys) }
    rejects { _ = try attempt.identity(message + "." + encoded(Data(repeating: 0, count: 256)), client: "client", keys: keys) }
    print("ChatGPT registration, scope, model and signed identity checks passed")
}

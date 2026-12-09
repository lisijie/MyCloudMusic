import Foundation

public enum SynologyError: LocalizedError, Equatable {
    case invalidConfiguration(String)
    case transport(String)
    case http(status: Int)
    case api(code: Int, message: String)
    case authentication(code: Int, message: String)
    case sessionExpired
    case audioStationUnavailable
    case playlistWritePermissionDenied
    case malformedResponse(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let detail):
            return detail
        case .transport(let detail):
            return "无法连接 NAS：\(detail)"
        case .http(let status):
            return "NAS 返回了异常状态（HTTP \(status)）"
        case .api(_, let message):
            return message
        case .authentication(_, let message):
            return message
        case .sessionExpired:
            return "登录已过期，请重新连接 NAS"
        case .audioStationUnavailable:
            return "没有找到 Audio Station，请先在群晖套件中心安装并启用它"
        case .playlistWritePermissionDenied:
            return "当前账号没有歌单写入权限"
        case .malformedResponse(let detail):
            return "无法解析 NAS 返回的数据：\(detail)"
        case .cancelled:
            return "操作已取消"
        }
    }

    public static func message(forAPICode code: Int) -> String {
        switch code {
        case 100: return "群晖 API 返回了未知错误"
        case 101: return "请求参数不正确"
        case 102: return "NAS 不支持该 API，请确认 DSM 与 Audio Station 版本"
        case 103: return "NAS 不支持该操作方法"
        case 104: return "API 版本不受支持"
        case 105: return "没有权限访问该内容，请在 DSM 中为账号开启 Audio Station 权限"
        case 106: return "登录已过期，请重新连接"
        case 107: return "账号已在其他设备登录"
        case 400: return "账号或密码不正确"
        case 401: return "账号已被停用"
        case 402: return "账号没有访问权限"
        case 403: return "该账号启用了两步验证，请输入动态验证码"
        case 404: return "动态验证码不正确或已过期"
        case 407: return "该 IP 已被封禁，请稍后再试"
        case 408: return "密码错误次数过多，请稍后再试"
        default: return "NAS 返回错误（代码 \(code)）"
        }
    }
}

public struct APIErrorInfo: Equatable, Sendable {
    public var code: Int
    public var message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

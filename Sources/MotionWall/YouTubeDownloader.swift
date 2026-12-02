import Foundation

/// Baixa vídeo do YouTube (e outros sites que o yt-dlp aceita) direto pelo app.
/// Só o vídeo, na melhor qualidade disponível — o áudio não é usado no papel de parede.
enum YouTubeDownloader {
    enum Failure: LocalizedError {
        case missing, invalidLink, failed(String)
        var errorDescription: String? {
            switch self {
            case .missing: "yt-dlp não encontrado. No Terminal: brew install yt-dlp"
            case .invalidLink: "Isso não parece um link. Cole o endereço completo do vídeo (https://…)."
            case .failed(let m): "Não consegui baixar.\n\(m)"
            }
        }
    }

    static var isAvailable: Bool { VideoConverter.tool("yt-dlp") != nil }

    /// Pasta onde os vídeos baixados ficam.
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")

    /// Baixa e devolve o caminho do arquivo. `progress` recebe de 0 a 1.
    static func download(_ link: String, to folder: URL = folder,
                         progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let ytdlp = VideoConverter.tool("yt-dlp") else { throw Failure.missing }
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: link), let scheme = url.scheme, scheme.hasPrefix("http") else {
            throw Failure.invalidLink
        }

        let r = try await VideoConverter.run(ytdlp, [
            "--no-playlist",                 // link com &list=… baixa só o vídeo
            "-f", "bv*/b",                   // só vídeo; se não houver separado, o melhor combinado
            // Ordem de preferência: resolução (até 8K) > fps > SDR (o app não converte HDR)
            // > download direto > mais bits. Sem isso o yt-dlp prefere AV1 mesmo com
            // metade dos dados do VP9 na mesma resolução.
            "-S", "res,fps,+hdr,proto,vbr",
            "-P", folder.path,
            "-o", "%(title).150B [%(id)s].%(ext)s",
            "--progress", "--newline",
            "--progress-template", "download:MWPROG %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s",
            "--print", "after_move:MWFILE %(filepath)s",
            "--", url.absoluteString,
        ]) { line in
            // MWPROG <baixado> <total> <total estimado>
            guard line.hasPrefix("MWPROG ") else { return }
            let parts = line.split(separator: " ").dropFirst().map { Double($0) }
            if let done = parts[safe: 0] ?? nil, let total = (parts[safe: 1] ?? nil) ?? (parts[safe: 2] ?? nil), total > 0 {
                progress(min(done / total, 1))
            }
        }
        if Task.isCancelled { throw CancellationError() }
        guard r.status == 0,
              let line = r.stdout.split(separator: "\n").last(where: { $0.hasPrefix("MWFILE ") })
        else {
            let msg = r.stderr.split(separator: "\n").filter { $0.contains("ERROR") }.last.map(String.init)
                ?? r.stderr.split(separator: "\n").suffix(2).joined(separator: "\n")
            throw Failure.failed(msg)
        }
        progress(1)
        return URL(fileURLWithPath: String(line.dropFirst("MWFILE ".count)))
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

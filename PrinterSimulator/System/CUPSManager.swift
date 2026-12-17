import Foundation

struct ShellResult {
    var status: Int32
    var output: String
    var succeeded: Bool { status == 0 }
}

enum Shell {
    /// Runs a command off the main thread and returns combined stdout/stderr.
    static func run(_ executable: String, _ arguments: [String]) async -> ShellResult {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            var env = ProcessInfo.processInfo.environment
            env["LANG"] = "en_US.UTF-8"
            env["LC_ALL"] = "en_US.UTF-8"
            process.environment = env
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            do {
                try process.run()
            } catch {
                return ShellResult(status: -1, output: error.localizedDescription)
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return ShellResult(status: process.terminationStatus,
                               output: String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }.value
    }

    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum CUPSError: LocalizedError {
    case command(String)

    var errorDescription: String? {
        switch self {
        case .command(let s): return s
        }
    }
}

/// Registers and removes the virtual printers as real CUPS queues using lpadmin/lpstat/lp.
enum CUPSManager {
    static let lpadmin = "/usr/sbin/lpadmin"
    static let lpstat = "/usr/bin/lpstat"
    static let lp = "/usr/bin/lp"

    /// Returns queue name → device URI for all CUPS queues.
    static func deviceURIs() async -> [String: String] {
        let result = await Shell.run(lpstat, ["-v"])
        var map: [String: String] = [:]
        for line in result.output.split(separator: "\n") {
            // "device for Sim_Buero_A4: ipp://127.0.0.1:8631/ipp/print/Sim_Buero_A4"
            guard let range = line.range(of: ": ") else { continue }
            let left = line[..<range.lowerBound]
            let uri = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard let queue = left.split(separator: " ").last else { continue }
            map[String(queue)] = uri
        }
        return map
    }

    /// Creates or updates the queue. Tries IPP Everywhere first (macOS queries our server for capabilities),
    /// then falls back to a generated PPD.
    @discardableResult
    static func install(_ printer: VirtualPrinter, port: UInt16, ppdDirectory: URL) async throws -> String {
        let uri = printer.deviceURI(port: port)
        let common = ["-p", printer.queueName, "-E", "-v", uri,
                      "-D", printer.displayName, "-L", printer.location,
                      "-o", "printer-is-shared=false"]

        var log: [String] = []
        let everywhere = await runAdmin(common + ["-m", "everywhere"])
        if everywhere.succeeded {
            return String(localized: "Added with IPP Everywhere (macOS queried the simulator for its capabilities).")
        }
        log.append(String(localized: "IPP Everywhere failed: \(everywhere.output)"))

        let ppdURL = try PPDGenerator.write(printer, to: ppdDirectory)
        let ppd = await runAdmin(common + ["-P", ppdURL.path])
        if ppd.succeeded {
            log.append(String(localized: "Added with a generated PPD file."))
            return log.joined(separator: "\n")
        }
        log.append(String(localized: "Adding with PPD failed: \(ppd.output)"))
        throw CUPSError.command(log.joined(separator: "\n"))
    }

    static func remove(queue: String) async throws {
        let result = await runAdmin(["-x", queue])
        if !result.succeeded {
            throw CUPSError.command(String(localized: "Removing failed: \(result.output)"))
        }
    }

    @discardableResult
    static func printFile(_ url: URL, queue: String, title: String, options: [String: String] = [:]) async throws -> String {
        var args = ["-d", queue, "-t", title]
        for (k, v) in options.sorted(by: { $0.key < $1.key }) { args += ["-o", "\(k)=\(v)"] }
        args.append(url.path)
        let result = await Shell.run(lp, args)
        guard result.succeeded else { throw CUPSError.command(String(localized: "Printing failed: \(result.output)")) }
        return result.output
    }

    /// Runs lpadmin; if CUPS denies access, retries once with an administrator prompt.
    private static func runAdmin(_ args: [String]) async -> ShellResult {
        let result = await Shell.run(lpadmin, args)
        let lower = result.output.lowercased()
        guard !result.succeeded, lower.contains("forbidden") || lower.contains("not authorized") || lower.contains("unauthorized") else {
            return result
        }
        let command = ([lpadmin] + args).map(Shell.quote).joined(separator: " ")
        let script = "do shell script \"\(command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        return await Shell.run("/usr/bin/osascript", ["-e", script])
    }
}

/// Fallback PPD used when `lpadmin -m everywhere` is not available.
enum PPDGenerator {
    static func write(_ p: VirtualPrinter, to directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(p.queueName).ppd")
        try make(p).write(to: url, atomically: true, encoding: .isoLatin1)
        return url
    }

    private static func ppdName(_ s: MediaSize) -> String {
        String(s.pwgName.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-" ? $0 : "_" })
    }

    private static func ascii(_ s: String) -> String {
        String(s.unicodeScalars.map { $0.isASCII && $0 != "\"" ? Character($0) : "_" })
    }

    private static func pts(_ v: Double) -> String { String(format: "%.2f", v) }

    static func make(_ p: VirtualPrinter) -> String {
        let model = ascii(p.makeAndModel)
        let marginPt = Double(p.margin) / 2540 * 72
        var s = """
        *PPD-Adobe: "4.3"
        *FormatVersion: "4.3"
        *FileVersion: "1.0"
        *LanguageVersion: English
        *LanguageEncoding: ISOLatin1
        *PCFileName: "SIMULAT.PPD"
        *Manufacturer: "Printer Simulator"
        *Product: "(\(model))"
        *ModelName: "\(model)"
        *ShortNickName: "\(model)"
        *NickName: "\(model)"
        *PSVersion: "(3010.000) 0"
        *LanguageLevel: "3"
        *ColorDevice: \(p.colorSupported ? "True" : "False")
        *DefaultColorSpace: \(p.colorSupported ? "RGB" : "Gray")
        *FileSystem: False
        *Throughput: "1"
        *LandscapeOrientation: Plus90
        *TTRasterizer: Type42
        *cupsVersion: 2.3
        *cupsLanguages: "en"
        *cupsFilter2: "application/vnd.cups-pdf application/pdf 10 -"

        """
        let def = ppdName(p.defaultMediaSize)
        for keyword in ["PageSize", "PageRegion"] {
            s += "*OpenUI *\(keyword)/Media Size: PickOne\n*OrderDependency: 10 AnySetup *\(keyword)\n*Default\(keyword): \(def)\n"
            for m in p.mediaSizes {
                s += "*\(keyword) \(ppdName(m))/\(ascii(m.displayName)): \"<</PageSize[\(pts(m.widthPoints)) \(pts(m.heightPoints))]>>setpagedevice\"\n"
            }
            s += "*CloseUI: *\(keyword)\n"
        }
        s += "*DefaultImageableArea: \(def)\n"
        for m in p.mediaSizes {
            s += "*ImageableArea \(ppdName(m)): \"\(pts(marginPt)) \(pts(marginPt)) \(pts(m.widthPoints - marginPt)) \(pts(m.heightPoints - marginPt))\"\n"
        }
        s += "*DefaultPaperDimension: \(def)\n"
        for m in p.mediaSizes {
            s += "*PaperDimension \(ppdName(m)): \"\(pts(m.widthPoints)) \(pts(m.heightPoints))\"\n"
        }
        if p.colorSupported {
            s += """
            *OpenUI *ColorModel/Color Mode: PickOne
            *OrderDependency: 10 AnySetup *ColorModel
            *DefaultColorModel: RGB
            *ColorModel Gray/Grayscale: ""
            *ColorModel RGB/Color: ""
            *CloseUI: *ColorModel

            """
        }
        if p.duplexSupported {
            s += """
            *OpenUI *Duplex/2-Sided Printing: PickOne
            *OrderDependency: 10 AnySetup *Duplex
            *DefaultDuplex: None
            *Duplex None/Off: "<</Duplex false>>setpagedevice"
            *Duplex DuplexNoTumble/Long Edge: "<</Duplex true/Tumble false>>setpagedevice"
            *Duplex DuplexTumble/Short Edge: "<</Duplex true/Tumble true>>setpagedevice"
            *CloseUI: *Duplex

            """
        }
        if p.mediaSources.count > 1 {
            s += "*OpenUI *InputSlot/Media Source: PickOne\n*OrderDependency: 10 AnySetup *InputSlot\n*DefaultInputSlot: \(p.mediaSources[0])\n"
            for src in p.mediaSources { s += "*InputSlot \(src)/\(ascii(IPPLabels.mediaSource(src))): \"\"\n" }
            s += "*CloseUI: *InputSlot\n"
        }
        let res = p.resolutions.contains(p.defaultResolution) ? p.defaultResolution : (p.resolutions.first ?? 300)
        s += "*DefaultResolution: \(res)dpi\n"
        return s
    }
}

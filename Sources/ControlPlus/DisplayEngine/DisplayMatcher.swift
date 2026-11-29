import CoreGraphics
import Foundation
import IOKit

/// Finds external DCP AV services in the IORegistry and pairs each with its CGDirectDisplayID.
enum DisplayMatcher {
    struct Candidate {
        let service: IOAVServiceRef
        let vendor: UInt32?
        let model: UInt32?
        let serial: UInt32?
        let productName: String?
    }

    struct Match {
        let displayID: CGDirectDisplayID
        let service: IOAVServiceRef
        let productName: String?
    }

    /// Walks the service plane. Each framebuffer (`AppleCLCD2` / `IOMobileFramebufferShim`)
    /// carries `DisplayAttributes` and is followed in the tree by its `DCPAVServiceProxy`;
    /// only proxies with `Location == "External"` are DDC candidates.
    static func externalCandidates() -> [Candidate] {
        var iterator = io_iterator_t()
        guard IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane,
                                       IOOptionBits(kIORegistryIterateRecursively),
                                       &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var result: [Candidate] = []
        var attributes: [String: Any]?

        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { break }
            defer { IOObjectRelease(entry) }

            let name = entryName(entry)
            if name.contains("AppleCLCD2") || name.contains("IOMobileFramebufferShim") {
                attributes = property(entry, "DisplayAttributes") as? [String: Any]
                continue
            }

            guard name == "DCPAVServiceProxy",
                  property(entry, "Location") as? String == "External",
                  let service = IOAVServiceCreateWithService(kCFAllocatorDefault, entry)?.takeRetainedValue()
            else { continue }

            let product = attributes?["ProductAttributes"] as? [String: Any]
            result.append(Candidate(
                service: service,
                vendor: vendorNumber(product),
                model: (product?["ProductID"] as? NSNumber)?.uint32Value,
                serial: (product?["SerialNumber"] as? NSNumber)?.uint32Value,
                productName: product?["ProductName"] as? String
            ))
            attributes = nil
        }
        return result
    }

    /// Pairs candidates with online external displays by EDID vendor / model / serial,
    /// falling back to registry order for anything left unmatched.
    static func match(_ candidates: [Candidate], to displayIDs: [CGDirectDisplayID]) -> [Match] {
        var scored: [(score: Int, candidate: Int, display: Int)] = []
        for (ci, candidate) in candidates.enumerated() {
            for (di, id) in displayIDs.enumerated() {
                var score = 0
                if let vendor = candidate.vendor, vendor == CGDisplayVendorNumber(id) { score += 1 } else if candidate.vendor != nil { continue }
                if let model = candidate.model, model == CGDisplayModelNumber(id) { score += 1 } else if candidate.model != nil { continue }
                if let serial = candidate.serial, serial != 0, serial == CGDisplaySerialNumber(id) { score += 1 }
                scored.append((score, ci, di))
            }
        }
        scored.sort { $0.score > $1.score }

        var usedCandidates = Set<Int>()
        var usedDisplays = Set<Int>()
        var matches: [Match] = []
        for entry in scored where !usedCandidates.contains(entry.candidate) && !usedDisplays.contains(entry.display) {
            usedCandidates.insert(entry.candidate)
            usedDisplays.insert(entry.display)
            let c = candidates[entry.candidate]
            matches.append(Match(displayID: displayIDs[entry.display], service: c.service, productName: c.productName))
        }

        // Order fallback for displays whose EDID data is missing from the registry.
        let leftoverCandidates = candidates.indices.filter { !usedCandidates.contains($0) }
        let leftoverDisplays = displayIDs.indices.filter { !usedDisplays.contains($0) }
        for (ci, di) in zip(leftoverCandidates, leftoverDisplays) {
            let c = candidates[ci]
            matches.append(Match(displayID: displayIDs[di], service: c.service, productName: c.productName))
        }
        return matches
    }

    static func onlineDisplays(builtIn: Bool) -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).filter {
            (CGDisplayIsBuiltin($0) != 0) == builtIn && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay
        }
    }

    // MARK: - IORegistry helpers

    private static func entryName(_ entry: io_registry_entry_t) -> String {
        var buffer = [CChar](repeating: 0, count: 128) // io_name_t
        guard IORegistryEntryGetName(entry, &buffer) == KERN_SUCCESS else { return "" }
        return String(cString: buffer)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// CoreGraphics reports the EDID manufacturer as the packed 16-bit EISA id
    /// (three 5-bit letters). Prefer the registry's numeric value, else pack the string.
    private static func vendorNumber(_ product: [String: Any]?) -> UInt32? {
        if let legacy = product?["LegacyManufacturerID"] as? NSNumber { return legacy.uint32Value }
        guard let id = product?["ManufacturerID"] as? String else { return nil }
        let letters = Array(id.uppercased().utf8)
        guard letters.count == 3, letters.allSatisfy({ $0 >= 65 && $0 <= 90 }) else { return nil }
        return letters.reduce(UInt32(0)) { ($0 << 5) | UInt32($1 - 64) }
    }
}

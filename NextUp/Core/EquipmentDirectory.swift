import Foundation

extension EquipmentType {
    /// An exact name and the same kind of resistance can identify a station someone
    /// added before it entered the catalog. Never rewrite their type or station IDs.
    var catalogID: String {
        guard category == .machine, id.hasPrefix("custom-") else { return id }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let builtIn = EquipmentCatalog.builtIn.first {
            $0.category == .machine && $0.name.caseInsensitiveCompare(cleaned) == .orderedSame &&
            $0.loading.localizedCaseInsensitiveContains(loading)
        }
        return builtIn?.id ?? id
    }
}

extension EquipmentInfo {
    func matches(_ required: String) -> Bool {
        typeID == required || (typeID.hasPrefix("custom-") && type?.catalogID == required)
    }
}

enum EquipmentDirectory {
    static let aliases: [String: String] = [
        "backExtensionMachine": "seated lumbar extension selectorized pin stack",
        "backExtension": "roman chair bodyweight hyperextension",
        "pecDeck": "pec fly chest fly reverse fly rear deltoid",
        "torsoRotation": "torso rotation oblique twist",
        "seatedRow": "low pulley row",
        "assistedPullup": "assist dip chin chin-up gravitron",
        "abMachine": "abdominal crunch",
        "latPulldown": "lat pull down cable",
        "platePulldown": "lat pull down hammer strength",
        "bicepsCurl": "arm curl bicep",
        "lyingLegCurl": "prone hamstring curl",
        "seatedLegCurl": "sitting hamstring curl",
        "legPress": "sled 45 degree angled",
        "hipThrustMachine": "glute drive bridge",
        "cable": "functional trainer crossover pulley",
        "multiHip": "rotary hip",
        "calfRaise": "standing calf",
        "hipAbduction": "outer thigh abductor",
        "hipAdduction": "inner thigh adductor",
    ]

    static func exercises(on type: EquipmentType, gym: GymInfo?) -> [ExerciseDef] {
        ExerciseCatalog.all.filter { exercise in
            exercise.equipment == type.id ||
            (exercise.equipment.hasPrefix("custom-") && exercise.equipmentType.catalogID == type.id &&
             Planner.isAvailable(exercise, gym: gym))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    struct Usage: Hashable {
        let typeID: String
        let group: MuscleGroup?
    }

    /// A station can serve several groups. A calf raise should not become a recent shrug.
    static func recentTypes(_ latest: [Usage: Date], group: MuscleGroup?) -> [String] {
        latest.filter { group == nil || $0.key.group == group }
            .sorted { $0.value == $1.value ? $0.key.typeID < $1.key.typeID : $0.value > $1.value }
            .map { $0.key.typeID }
    }

    /// Search preserves relevance. When browsing, promote at most three distinct matching types.
    static func sections(_ matches: [EquipmentType], recentIDs: [String], query: String)
        -> (recent: [EquipmentType], other: [EquipmentType]) {
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return ([], matches) }
        var seen = Set<String>()
        var recent: [EquipmentType] = []
        for id in recentIDs {
            guard let type = matches.first(where: { $0.id == id }), seen.insert(id).inserted else { continue }
            recent.append(type)
            if recent.count == 3 { break }
        }
        return (recent, matches.filter { !seen.contains($0.id) })
    }

    /// Name matches precede synonyms, exercise names and muscle groups. Within
    /// each section ordering is always alphabetical, regardless of insertion date.
    static func matching(_ query: String = "", group: MuscleGroup? = nil, gym: GymInfo? = nil,
                         onlyHere: Bool = false) -> [EquipmentType] {
        let words = ExerciseSearch.tokens(query)
        let types = EquipmentCatalog.all.filter { $0.catalogID == $0.id }
        let exercises = Dictionary(grouping: ExerciseCatalog.all, by: { $0.equipmentType.catalogID })
        let stations = Dictionary(grouping: gym?.equipment ?? [], by: { $0.type?.catalogID ?? $0.typeID })
        var direct: [EquipmentType] = [], related: [EquipmentType] = []
        for type in types.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            let here = stations[type.id] ?? []
            if onlyHere && here.isEmpty { continue }
            let options = exercises[type.id] ?? []
            if let group, !options.contains(where: { $0.muscle.group == group }) { continue }
            if words.isEmpty { direct.append(type); continue }
            let names = [type.name] + here.map(\.name)
            func matches(_ text: String) -> Bool {
                let tokens = ExerciseSearch.tokens(text)
                return words.allSatisfy { word in tokens.contains { $0.hasPrefix(word) } }
            }
            let title = names.joined(separator: " ")
            if matches(title) {
                direct.append(type)
            } else {
                let movements = options.map { "\($0.name) \($0.muscle.title) \($0.muscle.group.title)" }
                if matches(([title, aliases[type.id] ?? "", type.loading] + movements).joined(separator: " ")) {
                    related.append(type)
                }
            }
        }
        return direct + related
    }
}

import Foundation

/// Invented ensembles, events and scores, for development only.
/// Dates are relative to today, so there is always something open and something scored.
enum SampleData {
    static func events(now: Date) -> [Event] {
        func day(_ offset: Int) -> Date { now.addingTimeInterval(Double(offset) * 86_400) }

        return [
            Event(id: "dci-river-city", circuit: .dci, name: "River City Brass Classic",
                  city: "Louisville, KY", timeZoneID: "America/Kentucky/Louisville", startsAt: day(-6),
                  contests: [
                    contest("dci-river-city-world", "World Class", day(-6), corps,
                            [88.45, 90.125, 86.3, 88.45, 83.75, 81.2]),
                    contest("dci-river-city-open", "Open Class", day(-6), openCorps, [71.6, 74.05, 69.9])
                  ]),
            Event(id: "wgi-lakeshore", circuit: .wgi, name: "Lakeshore Regional",
                  city: "Grand Rapids, MI", timeZoneID: "America/Detroit", startsAt: day(-2),
                  contests: [
                    contest("wgi-lakeshore-guard-a", "Guard · Independent A", day(-2), guards,
                            [78.9, 81.35, 76.2, 80.1]),
                    contest("wgi-lakeshore-perc-open", "Percussion · Scholastic Open", day(-2), percussion,
                            [84.15, 82.6, 85.05])
                  ]),
            Event(id: "dci-prairie", circuit: .dci, name: "Prairie Thunder",
                  city: "Omaha, NE", timeZoneID: "America/Chicago", startsAt: day(1),
                  contests: [
                    contest("dci-prairie-world", "World Class", day(1), corps),
                    contest("dci-prairie-open", "Open Class", day(1), openCorps)
                  ]),
            Event(id: "wgi-desert", circuit: .wgi, name: "Desert Regional",
                  city: "Mesa, AZ", timeZoneID: "America/Phoenix", startsAt: day(4),
                  contests: [
                    contest("wgi-desert-guard-a", "Guard · Independent A", day(4), guards),
                    contest("wgi-desert-perc-open", "Percussion · Scholastic Open", day(4), percussion),
                    contest("wgi-desert-winds", "Winds · Independent Open", day(4), winds)
                  ]),
            Event(id: "dci-coastal", circuit: .dci, name: "Coastal Showcase",
                  city: "San Diego, CA", timeZoneID: "America/Los_Angeles", startsAt: day(9),
                  contests: [contest("dci-coastal-world", "World Class", day(9), corps)])
        ]
    }

    /// Picks for the finished events, so the scoring screens have something to show.
    static let picks: [Pick] = [
        Pick(contestID: "dci-river-city-world",
             ranking: ["iron-harbor", "northern-lanterns", "copper-canyon", "high-meridian", "river-sentinels"],
             scores: ["iron-harbor": 89.5, "northern-lanterns": 88.6, "copper-canyon": 87.0, "high-meridian": 85.1]),
        Pick(contestID: "wgi-lakeshore-guard-a",
             ranking: ["paper-lantern", "velvet-hour", "ninth-street", "field-notes"],
             scores: ["paper-lantern": 81.0, "velvet-hour": 80.4])
    ]

    private static let corps = [
        ensemble("Northern Lanterns", "Duluth, MN"), ensemble("Iron Harbor", "Erie, PA"),
        ensemble("Copper Canyon", "Tucson, AZ"), ensemble("High Meridian", "Denver, CO"),
        ensemble("River Sentinels", "Memphis, TN"), ensemble("Gulf Vanguard Brass", "Mobile, AL")
    ]
    private static let openCorps = [
        ensemble("Cedar Regiment", "Eugene, OR"), ensemble("Harvest Guard", "Salina, KS"),
        ensemble("Blue Hollow", "Roanoke, VA")
    ]
    private static let guards = [
        ensemble("Velvet Hour", "Columbus, OH"), ensemble("Paper Lantern", "Ann Arbor, MI"),
        ensemble("Field Notes", "Madison, WI"), ensemble("Ninth Street", "Dayton, OH")
    ]
    private static let percussion = [
        ensemble("Westbrook HS", "Westbrook, IL"), ensemble("Falcon Ridge HS", "Falcon Ridge, IN"),
        ensemble("Lakeview Central HS", "Lakeview, MI")
    ]
    private static let winds = [
        ensemble("Aether Winds", "Phoenix, AZ"), ensemble("Sixth Breath", "Las Vegas, NV"),
        ensemble("Open Air Project", "El Paso, TX")
    ]

    private static func ensemble(_ name: String, _ hometown: String) -> Ensemble {
        Ensemble(id: name.lowercased().replacingOccurrences(of: " ", with: "-"),
                 name: name, hometown: hometown)
    }

    private static func contest(_ id: String, _ name: String, _ locksAt: Date,
                                _ lineup: [Ensemble], _ totals: [Double] = []) -> Contest {
        Contest(id: id, name: name, locksAt: locksAt, lineup: lineup,
                scores: zip(lineup, totals).map { Score(ensembleID: $0.id, total: $1) })
    }
}

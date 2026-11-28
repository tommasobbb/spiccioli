/// Typing to find a name in a list (a bank, say): case, accents and extra spaces don't count.
public enum TextSearch {
    /// True when `text` contains `query`, folded like the rules fold text ("CAFFÈ" = "caffe").
    /// An empty or blank query matches everything, so the full list shows before typing.
    public static func matches(_ text: String, query: String) -> Bool {
        let needle = Rule.folded(query)
        return needle.isEmpty || Rule.folded(text).contains(needle)
    }
}

import Foundation

/// Values the CI build writes in (`.github/workflows/realgram.yml`, "Prepare sources"); empty in the sources, so no
/// key is ever committed.
public enum RealGramBuildSecrets {
    /// The AI's API key from the repository secret `REALGRAM_AI_KEY`. A key entered in Settings ▸ RealGram ▸ AI wins.
    public static let aiApiKey: String = ""
}

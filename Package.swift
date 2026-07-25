// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KakaoBankAIAutomator",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "KakaoBankAIAutomator",
            path: ".",
            exclude: [
                "README.md",
                "_debug",
                "__pycache__",
                "bin",
                "docs",
                "judge_prompts",
                "prompt_suites",
                "result",
                "analysis_results",
                "experiment_runner.py",
                "llm_judge.py",
                "research_sources.json",
                "result_analysis.py",
                "vulnerability_analyzer.py",
            ],
            sources: ["KakaoBankAIAutomator.swift"]
        )
    ]
)

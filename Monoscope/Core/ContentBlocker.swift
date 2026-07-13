//
//  ContentBlocker.swift
//  Monoscope
//
//  Manages WKContentRuleList for native ad blocking
//

import Foundation
import WebKit

class ContentBlocker {
    static let shared = ContentBlocker()

    private enum RuleSet {
        case standard
        case strict

        var identifier: String {
            switch self {
            case .standard:
                return Constants.AdBlocker.ruleListIdentifier
            case .strict:
                return Constants.AdBlocker.strictRuleListIdentifier
            }
        }

        var resourceName: String {
            switch self {
            case .standard:
                return Constants.AdBlocker.filterRulesFilename
            case .strict:
                return Constants.AdBlocker.filterRulesStrictFilename
            }
        }

        var description: String {
            switch self {
            case .standard:
                return "standard"
            case .strict:
                return "strict"
            }
        }
    }

    private var cachedRuleList: WKContentRuleList?
    private var cachedStrictRuleList: WKContentRuleList?
    private let standardRuleLoad = SingleFlight<WKContentRuleList?>()
    private let strictRuleLoad = SingleFlight<WKContentRuleList?>()

    private init() {}

    /// Applies content blocking rules to a WKWebViewConfiguration
    /// - Parameter configuration: The configuration to apply rules to
    /// - Parameter completion: Called when rules are applied or if an error occurs
    func applyRules(to configuration: WKWebViewConfiguration, completion: @escaping (Bool) -> Void) {
        let strictModeEnabled = SettingsStore.shared.settings.strictAdBlocking

        applyStandardRules(to: configuration) { [weak self] standardSuccess in
            guard let self else {
                completion(standardSuccess)
                return
            }

            if strictModeEnabled {
                self.applyStrictRules(to: configuration) { _ in
                    completion(standardSuccess)
                }
            } else {
                completion(standardSuccess)
            }
        }
    }

    private func applyStandardRules(to configuration: WKWebViewConfiguration, completion: @escaping (Bool) -> Void) {
        if let ruleList = cachedRuleList {
            configuration.userContentController.add(ruleList)
            completion(true)
            return
        }

        standardRuleLoad.run(operation: { [weak self] finish in
            self?.loadRuleList(.standard, completion: finish)
        }) { [weak self] ruleList in
            guard let self, let ruleList else {
                debugLog("⚠️ Failed to compile content blocking rules")
                completion(false)
                return
            }

            self.cachedRuleList = ruleList
            configuration.userContentController.add(ruleList)
            completion(true)
        }
    }

    private func applyStrictRules(to configuration: WKWebViewConfiguration, completion: @escaping (Bool) -> Void) {
        if let ruleList = cachedStrictRuleList {
            configuration.userContentController.add(ruleList)
            completion(true)
            return
        }

        strictRuleLoad.run(operation: { [weak self] finish in
            self?.loadRuleList(.strict, completion: finish)
        }) { [weak self] ruleList in
            guard let self, let ruleList else {
                debugLog("⚠️ Failed to compile strict content blocking rules")
                completion(false)
                return
            }

            self.cachedStrictRuleList = ruleList
            configuration.userContentController.add(ruleList)
            completion(true)
        }
    }

    private func loadRuleList(_ ruleSet: RuleSet, completion: @escaping (WKContentRuleList?) -> Void) {
        WKContentRuleListStore.default().lookUpContentRuleList(forIdentifier: ruleSet.identifier) { [weak self] ruleList, _ in
            if let ruleList {
                debugLog("✅ Loaded cached \(ruleSet.description) content blocking rules")
                completion(ruleList)
                return
            }

            self?.compileRuleList(ruleSet, completion: completion)
        }
    }

    private func compileRuleList(_ ruleSet: RuleSet, completion: @escaping (WKContentRuleList?) -> Void) {
        debugLog("📦 Compiling \(ruleSet.description) content blocking rules...")

        guard let rulesURL = Bundle.main.url(
            forResource: ruleSet.resourceName,
            withExtension: Constants.AdBlocker.filterRulesExtension
        ),
              let rulesData = try? Data(contentsOf: rulesURL),
              let rulesJSON = String(data: rulesData, encoding: .utf8) else {
            debugLog("❌ Failed to load \(ruleSet.resourceName).\(Constants.AdBlocker.filterRulesExtension) from bundle")
            completion(nil)
            return
        }

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: ruleSet.identifier,
            encodedContentRuleList: rulesJSON
        ) { ruleList, error in
            if let error = error {
                debugLog("❌ Failed to compile content rules: \(error.localizedDescription)")
                completion(nil)
                return
            }

            debugLog("✅ Successfully compiled content blocking rules")
            completion(ruleList)
        }
    }
}

// Coalesces callers so an asynchronous operation runs only once at a time.
final class SingleFlight<Value> {
    private var isRunning = false
    private var completions: [(Value) -> Void] = []

    func run(
        operation: (@escaping (Value) -> Void) -> Void,
        completion: @escaping (Value) -> Void
    ) {
        dispatchPrecondition(condition: .onQueue(.main))
        completions.append(completion)

        guard !isRunning else { return }
        isRunning = true

        operation { [weak self] value in
            DispatchQueue.main.async {
                self?.finish(with: value)
            }
        }
    }

    private func finish(with value: Value) {
        let pendingCompletions = completions
        completions.removeAll()
        isRunning = false

        for completion in pendingCompletions {
            completion(value)
        }
    }
}

import Foundation

/// Interface strings. User-defined names are not here; those are `Bilingual` values.
enum L10n {
    /// Keys that have no sentence in one of the two languages.
    static var missingTranslations: [String] {
        Key.allCases.filter { en[$0] == nil || tr[$0] == nil }.map(\.rawValue)
    }

    enum Key: String, CaseIterable {
        case aboutApplication
        case clearSearch
        case forming, contextCreated, collectionCreated, changesSaved, connectionsSaved, identityTagline
        case somethingWentWrong, ok, cancel, add, create, delete, rename, remove, link
        case name, sameIfEmpty, otherLanguages
        case language, turkish, english, userSettings
        case workspaces, noWorkspaces, contexts, noContexts
        case addWorkspace, rescan, renameWorkspace, showInFinder, removeWorkspace
        case removeWorkspaceTitle, removeWorkspaceMessage
        case deleteContext, newContext, deleteSet, deleteSetTitle, deleteSetMessage
        case definitions
        case kinds, roles, relations
        case selectKind, selectKindDetail
        case newKind, newStatus, newRole, closed, initial
        case statusesFooter, deleteKind, deleteKindFooter, kindDeleteConfirm, kindUsedBy
        case rolesFooter, relationFooter
        case label, inverse
        case indexing, indexingItems, itemsCount, estimating, remaining
        case syncing, aboutSeconds, aboutMinutes, aboutHours, fewSeconds
        case welcomeTitle, welcomeBody, chooseFolderTitle, chooseFolderBody, chooseFolderHint
        case addWorkspacePanel, addWorkspaceMessage, addPanelButton
        case linkToContexts, info, infoHelp, rescanHelp
        case emptyFolder, enclosingFolder
        case open, showContents, quickLook
        case noSelection, noSelectionDetail
        case assets, noAssets, relationsSection, noOtherContext, relationPlaceholder, choose
        case metadata, deleteContextButton, deleteContextMessage
        case newContextSection, newRoleSection, keepActive
        case contextsSection, notLinked
        case key, value
        case active, archived
        case keepsActiveHelp, archivesHelp
        case missing, fileKind, state, size, items, modified, created, pathExtension, path
        case graphEmpty, graphEmptyDetail, contextHelp, assetHelp, assetMissingHelp
        case graphMap, graphExplore, graphStart, graphStartDetail, graphMore
        case closedMark
        case stopScanning
        case statuses, status, role, symbol, symbolPrompt, unknownSymbol
        case moveUp, moveDown, deleteStatus, deleteRole, deleteRelation
        case whenCloses, archive, keepActiveShort, behaviorHelp
        case title, kind, relation, context
        case titlePrompt
        case linkHelp
        case stopHelp
        case missingHelp
        case viewTree, viewTable, viewGraph, viewForm
        case save, columnName
        case sets, setsAndContexts, newSet, setDescription, includeDescendants, addToSet
        case viewDetails, noMatches, typeToSearch
        case relateFiles, relateSets, newChildContext, newChildSet, removeFromSet
        case searchFiles, structureEmpty, fileNotInWorkspace
        case back, forward, goToItem, relationNote, object, noObjectSelected, lookIn, allWorkspaces, includeContentsHelp
        case icon, chooseIcon, iconFromFile, clearIcon
        case contextNotFound, renameWorkspaceTitle, removeRelation
        case oneItem, unlink, deleteNamed
        case folder, document
        case features, templates, newTemplate, noFeatureTemplates, noTemplatesYet
        case addTemplate, template, field, addField, deleteField, deleteTemplate
        case fieldType, required, options, multiple, columns, addColumn, addOption, addRow
        case typeText, typeNumber, typeDate, typeList, typeTable
        case setDate, clearValue, featuresHint, listNeedsOption, tableNeedsColumn
        case featureUsedTitle, featureUsedMessage, removeFromAll, keepAsIs
    }

    static func text(_ key: Key, _ language: AppLanguage) -> String {
        (language == .tr ? tr : en)[key] ?? en[key] ?? key.rawValue
    }

    /// Turns a store or engine code (`kindInUse|2`) into a sentence. Unknown text is returned as-is.
    static func message(_ raw: String, _ language: AppLanguage) -> String {
        let parts = raw.split(separator: "|", maxSplits: 1).map(String.init)
        guard let code = parts.first, !code.isEmpty else { return raw }
        let detail = parts.count > 1 ? parts[1] : ""
        let count = Int(detail) ?? 0
        switch code {
        case "kindInUse":
            return language == .tr
                ? "Bu tür \(count) bağlamda kullanılıyor. Önce onları değiştir veya sil."
                : "This kind is used by \(count) context(s). Change or delete them first."
        case "statusInUse":
            return language == .tr
                ? "Bu durum \(count) bağlamda kullanılıyor. Önce onları başka bir duruma al."
                : "This status is used by \(count) context(s). Move them to another status first."
        case "lastStatus":
            return language == .tr ? "Bir türün en az bir durumu olmalı." : "A kind needs at least one status."
        case "roleInUse":
            return language == .tr
                ? "Bu rol \(count) bağlantıda kullanılıyor. Önce onları kaldır."
                : "This role is used by \(count) link(s). Unlink them first."
        case "relationInUse":
            return language == .tr
                ? "Bu ilişki \(count) yerde kullanılıyor. Önce onları kaldır."
                : "This relation type is used by \(count) relation(s). Remove them first."
        case "kindNoStatus":
            return language == .tr ? "Bu türün durumu yok." : "This kind has no statuses."
        case "emptyName":
            return language == .tr ? "Ad boş olamaz." : "The name cannot be empty."
        case "contextUnreadable":
            return language == .tr ? "Yeni bağlam okunamadı." : "The new context could not be read back."
        case "workspaceOverlap":
            return language == .tr
                ? "Bu klasör “\(detail)” çalışma alanıyla çakışıyor."
                : "This folder overlaps the workspace “\(detail)”."
        case "bookmarkFailed":
            return language == .tr
                ? "Yeniden başlatınca “\(detail)” klasörüne erişim kaybolabilir."
                : "contextera may lose access to this folder after a restart: \(detail)"
        case "accessLost":
            return language == .tr
                ? "Erişim kayboldu. Klasörü kaldırıp yeniden ekle. (\(detail))"
                : "Access lost. Remove and add the folder again. (\(detail))"
        case "unreachable":
            return language == .tr
                ? "Klasöre ulaşılamıyor. Bir şey değiştirilmedi; geri gelince yeniden bakılacak."
                : "Folder not reachable. Nothing was changed; it will be checked again when it is back."
        case "scanFailed":
            return language == .tr ? "Tarama başarısız: \(detail)" : "Scan failed: \(detail)"
        case "watchUnavailable":
            return language == .tr
                ? "Canlı izleme yok. Değişiklikler için Yeniden tara’yı kullan."
                : "Live updates unavailable; use Rescan to pick up changes."
        case "changesFailed":
            return language == .tr ? "Değişiklikler uygulanamadı: \(detail)" : "Could not apply changes: \(detail)"
        case "indexFailed":
            return language == .tr ? "İndeks yüklenemedi: \(detail)" : "Could not load the index: \(detail)"
        case "openFailed":
            return language == .tr ? "\(detail) açılamadı." : "Could not open \(detail)."
        case "fileNotInWorkspace":
            return language == .tr
                ? "“\(detail)” bir çalışma alanında değil. Önce klasörünü ekle."
                : "“\(detail)” is not in a workspace. Add its folder first."
        case "templateInUse":
            return language == .tr
                ? "Bu şablon \(count) yerde seçili. Önce oradan kaldır."
                : "This template is selected in \(count) place(s). Remove it there first."
        case "tooManyTemplates":
            return language == .tr ? "En fazla \(FeatureLimits.templates) şablon olabilir." : "At most \(FeatureLimits.templates) templates."
        case "tooManyFields":
            return language == .tr ? "Bir şablonda en fazla \(FeatureLimits.fields) alan olabilir." : "A template can have at most \(FeatureLimits.fields) fields."
        case "tooManyColumns":
            return language == .tr ? "Bir tabloda 1 ile \(FeatureLimits.columns) arasında sütun olmalı." : "A table needs between 1 and \(FeatureLimits.columns) columns."
        case "tooManyOptions":
            return language == .tr ? "En fazla \(FeatureLimits.options) seçenek olabilir." : "At most \(FeatureLimits.options) options."
        case "duplicateTitle":
            return language == .tr ? "Aynı ad iki kez kullanılamaz." : "That name is already used."
        case "badFeatureValue":
            return language == .tr ? "Değer bu alana uymuyor." : "This value doesn't match the field."
        case "contextCycle":
            return language == .tr ? "Bir bağlam kendisinin içine alınamaz." : "A context cannot contain itself."
        case "collectionCycle":
            return language == .tr ? "Bir küme kendisinin içine alınamaz." : "A set cannot contain itself."
        case "sameEnd":
            return language == .tr ? "Bir şeyi kendisiyle ilişkilendiremezsin." : "Something cannot be related to itself."
        case "iconTooLarge":
            return language == .tr ? "İkon çok büyük. Daha küçük bir görsel seç." : "That icon is too large. Choose a smaller image."
        case "tooManyDescendants":
            return language == .tr
                ? "Klasörün altında \(count) öğeden fazlası var. Altındakiler eklenmedi."
                : "The folder holds more than \(count) items. Its contents were not included."
        default:
            return raw
        }
    }

    static func duration(_ seconds: TimeInterval, _ language: AppLanguage) -> String {
        if seconds < 5 { return text(.fewSeconds, language) }
        if seconds < 60 {
            let value = Int((seconds / 5).rounded(.up)) * 5
            return language == .tr ? "yaklaşık \(value) sn" : "about \(value) s"
        }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 {
            return language == .tr ? "yaklaşık \(minutes) dk" : "about \(minutes) min"
        }
        let hours = String(format: "%.1f", seconds / 3600)
        return language == .tr ? "yaklaşık \(hours) sa" : "about \(hours) h"
    }

    private static let en: [Key: String] = [
        .aboutApplication: "About contextera",
        .clearSearch: "Clear search",
        .forming: "Taking shape…", .contextCreated: "Context created", .collectionCreated: "Set created",
        .changesSaved: "Changes saved", .connectionsSaved: "Connections saved",
        .identityTagline: "Files. Ideas. Connections.",
        .somethingWentWrong: "Something went wrong", .ok: "OK", .cancel: "Cancel",
        .add: "Add", .create: "Create", .delete: "Delete", .rename: "Rename", .remove: "Remove", .link: "Link",
        .name: "Name", .sameIfEmpty: "Leave empty to use the same text", .otherLanguages: "Other languages",
        .language: "Language", .turkish: "Türkçe", .english: "English", .userSettings: "User Settings",
        .workspaces: "Workspaces", .noWorkspaces: "No workspaces yet",
        .contexts: "Contexts", .noContexts: "No contexts yet",
        .addWorkspace: "Add Workspace", .rescan: "Rescan", .renameWorkspace: "Rename…",
        .showInFinder: "Show in Finder", .removeWorkspace: "Remove Workspace…",
        .removeWorkspaceTitle: "Remove this workspace?",
        .removeWorkspaceMessage: "contextera stops watching the folder. Files stay where they are, and items linked to contexts keep their links.",
        .deleteContext: "Delete Context", .newContext: "New Context",
        .deleteSet: "Delete Set…", .deleteSetTitle: "Delete the set “%@”?",
        .deleteSetMessage: "Sets inside it move up. Files stay where they are.",
        .definitions: "Definitions",
        .kinds: "Kinds", .roles: "Roles", .relations: "Relations",
        .selectKind: "Select a kind",
        .selectKindDetail: "Kinds describe what a context is: a problem, a need, a concept…",
        .newKind: "New kind", .newStatus: "New status", .newRole: "New role", .closed: "Closed", .initial: "Initial",
        .statusesFooter: "The first status is given to new contexts. Closed statuses let assets with an archiving role fall into the archive.",
        .deleteKind: "Delete Kind", .deleteKindFooter: "Only kinds that no context uses can be deleted.",
        .kindDeleteConfirm: "Delete the kind “%@”?",
        .kindUsedBy: "This kind is used by %d context(s), so it stays:\n%@",
        .rolesFooter: "A role says what an asset is for in a context. Only roles that no link uses can be deleted.",
        .relationFooter: "A relation reads as “A label B” from one side and “B inverse A” from the other. Leave the inverse empty for symmetric relations.",
        .label: "Label", .inverse: "Inverse",
        .indexing: "Indexing", .indexingItems: "Indexing · %@ items", .itemsCount: "%@ items",
        .estimating: "estimating…", .remaining: "%@ left", .syncing: "Syncing",
        .fewSeconds: "a few seconds", .aboutSeconds: "", .aboutMinutes: "", .aboutHours: "",
        .welcomeTitle: "Give your files a context",
        .welcomeBody: "Add one or more folders as workspaces. contextera keeps them indexed, and lets you tie any file, folder or app to the problems, needs and ideas it belongs to.",
        .chooseFolderTitle: "Choose a folder",
        .chooseFolderBody: "Pick a root folder to start building your contextual filesystem.",
        .chooseFolderHint: "Use Add Workspace in the sidebar.",
        .addWorkspacePanel: "Add a workspace",
        .addWorkspaceMessage: "contextera indexes the folder and keeps it up to date. Files are never moved or changed. iCloud Drive and Google Drive folders can be chosen here.",
        .addPanelButton: "Add",
        .linkToContexts: "Link to Contexts…", .info: "Info",
        .infoHelp: "Show contexts and metadata of the selected item",
        .rescanHelp: "Scan the whole workspace again",
        .emptyFolder: "Empty folder", .enclosingFolder: "Enclosing folder",
        .open: "Open", .showContents: "Show Contents", .quickLook: "Quick Look",
        .noSelection: "No Selection", .noSelectionDetail: "Select a single item to see its contexts and metadata.",
        .assets: "Assets",
        .noAssets: "No assets yet. Select items in the workspace and choose Link to Contexts.",
        .relationsSection: "Relations",
        .noOtherContext: "Create another context to relate it to this one.",
        .relationPlaceholder: "Relation…", .choose: "Choose…",
        .metadata: "Metadata", .deleteContextButton: "Delete Context…",
        .deleteContextMessage: "Its links and relations are removed. Files are not touched.",
        .newContextSection: "New context", .newRoleSection: "New role",
        .keepActive: "Keep active when the context closes",
        .contextsSection: "Contexts", .notLinked: "Not linked to any context.",
        .key: "Key", .value: "Value",
        .active: "Active", .archived: "Archived",
        .keepsActiveHelp: "Stays active when the context closes",
        .archivesHelp: "Archived when the context closes",
        .missing: "Missing", .fileKind: "Kind", .state: "State", .size: "Size", .items: "Items",
        .modified: "Modified", .created: "Created", .pathExtension: "Extension", .path: "Path",
        .graphEmpty: "Nothing to draw yet",
        .graphEmptyDetail: "Create contexts and link items to them; they show up here with their relations.",
        .graphMap: "Whole map", .graphExplore: "Explore",
        .graphStart: "Choose a context to start",
        .graphStartDetail: "The map grows from what you open. Click a context to bring in what it is tied to.",
        .graphMore: "Show %d more",
        .contextHelp: "%@ · %@. Double-click to open.",
        .assetHelp: "%@. Double-click to open.",
        .assetMissingHelp: "%@ (missing)",
        .closedMark: "closed",
        .stopScanning: "Stop scanning",
        .statuses: "Statuses", .status: "Status", .role: "Role", .symbol: "Symbol",
        .symbolPrompt: "SF Symbol name, e.g. lightbulb", .unknownSymbol: "Unknown symbol name",
        .moveUp: "Move up", .moveDown: "Move down", .deleteStatus: "Delete status",
        .deleteRole: "Delete role", .deleteRelation: "Delete relation type",
        .whenCloses: "When the context closes", .archive: "Archive", .keepActiveShort: "Keep active",
        .behaviorHelp: "What happens to the asset when its context closes",
        .title: "Title", .kind: "Kind", .relation: "Relation", .context: "Context",
        .titlePrompt: "What is this about?",
        .linkHelp: "Link the selected items to one or more contexts",
        .stopHelp: "Stop scanning; the previous index stays",
        .missingHelp: "Not found at its last known location. Its contexts are kept.",
        .viewTree: "Tree", .viewTable: "Table", .viewGraph: "Graph", .viewForm: "Form",
        .save: "Save", .columnName: "Column name",
        .sets: "Sets", .setsAndContexts: "Sets and contexts", .newSet: "New set", .setDescription: "Description",
        .viewDetails: "View details", .noMatches: "No matches", .typeToSearch: "Type a name, or choose a set or context",
        .includeDescendants: "Include items inside folders",
        .includeContentsHelp: "Items inside keep the templates they already have. This template is added beside those, and values they already filled are left as they are. Turning this off stops copying; it does not remove what was copied.",
        .addToSet: "Add to set",
        .relateFiles: "Relate to an object", .relateSets: "Relate to a set",
        .newChildContext: "Context inside this", .newChildSet: "Set inside this",
        .removeFromSet: "Remove from set",
        .searchFiles: "Find an object", .structureEmpty: "Nothing here yet",
        .fileNotInWorkspace: "Not in a workspace",
        .back: "Back", .forward: "Forward", .goToItem: "Show where it is",
        .relationNote: "Description", .object: "Object", .noObjectSelected: "Nothing selected",
        .lookIn: "Look in", .allWorkspaces: "All workspaces",
        .icon: "Icon", .chooseIcon: "Choose an icon", .iconFromFile: "Choose from a file…", .clearIcon: "Remove icon",
        .contextNotFound: "Context not found", .renameWorkspaceTitle: "Rename Workspace",
        .removeRelation: "Remove relation",
        .oneItem: "1 item", .unlink: "Unlink",
        .deleteNamed: "Delete “%@”?",
        .folder: "Folder", .document: "Document",
        .features: "Features", .templates: "Templates", .newTemplate: "New template",
        .noFeatureTemplates: "No templates yet. Create them in Settings.",
        .noTemplatesYet: "No templates yet",
        .addTemplate: "Add template", .template: "Template", .field: "Field",
        .addField: "Add field", .deleteField: "Delete field", .deleteTemplate: "Delete template",
        .fieldType: "Type", .required: "Required", .options: "Options", .multiple: "Multiple",
        .columns: "Columns", .addColumn: "Add column", .addOption: "Add option", .addRow: "Add row",
        .typeText: "Text", .typeNumber: "Number", .typeDate: "Date", .typeList: "List", .typeTable: "Table",
        .setDate: "Set date", .clearValue: "Clear",
        .featuresHint: "A template is a set of fields. Select it on a context, a definition, or a file.",
        .listNeedsOption: "A list needs at least one option.",
        .tableNeedsColumn: "A table needs at least one column.",
        .featureUsedTitle: "Used in %d place(s)",
        .featureUsedMessage: "Remove it from all of them, or leave it where it is.",
        .removeFromAll: "Remove from all", .keepAsIs: "Keep it"
    ]

    private static let tr: [Key: String] = [
        .aboutApplication: "contextera Hakkında",
        .clearSearch: "Aramayı temizle",
        .forming: "Şekilleniyor…", .contextCreated: "Bağlam oluşturuldu", .collectionCreated: "Küme oluşturuldu",
        .changesSaved: "Değişiklikler kaydedildi", .connectionsSaved: "Bağlantılar kaydedildi",
        .identityTagline: "Dosyalar. Fikirler. Bağlantılar.",
        .somethingWentWrong: "Bir şeyler ters gitti", .ok: "Tamam", .cancel: "Vazgeç",
        .add: "Ekle", .create: "Oluştur", .delete: "Sil", .rename: "Yeniden adlandır", .remove: "Kaldır", .link: "Bağla",
        .name: "Ad", .sameIfEmpty: "Boş bırakırsan aynı metin kullanılır", .otherLanguages: "Diğer diller",
        .language: "Dil", .turkish: "Türkçe", .english: "English", .userSettings: "Kullanıcı ayarları",
        .workspaces: "Çalışma alanları", .noWorkspaces: "Henüz çalışma alanı yok",
        .contexts: "Bağlamlar", .noContexts: "Henüz bağlam yok",
        .addWorkspace: "Çalışma alanı ekle", .rescan: "Yeniden tara", .renameWorkspace: "Yeniden adlandır…",
        .showInFinder: "Finder’da göster", .removeWorkspace: "Çalışma alanını kaldır…",
        .removeWorkspaceTitle: "Bu çalışma alanı kaldırılsın mı?",
        .removeWorkspaceMessage: "contextera klasörü izlemeyi bırakır. Dosyalar yerinde kalır; bağlamlara bağlı öğelerin bağları durur.",
        .deleteContext: "Bağlamı sil", .newContext: "Yeni bağlam",
        .deleteSet: "Kümeyi sil…", .deleteSetTitle: "“%@” kümesi silinsin mi?",
        .deleteSetMessage: "İçindeki kümeler bir üste çıkar. Dosyalar yerinde kalır.",
        .definitions: "Tanımlar",
        .kinds: "Türler", .roles: "Roller", .relations: "İlişkiler",
        .selectKind: "Bir tür seç",
        .selectKindDetail: "Tür, bir bağlamın ne olduğunu söyler: sorun, ihtiyaç, kavram…",
        .newKind: "Yeni tür", .newStatus: "Yeni durum", .newRole: "Yeni rol", .closed: "Kapalı", .initial: "Başlangıç",
        .statusesFooter: "İlk durum yeni bağlamlara verilir. Kapalı durumlar, arşivlenen role sahip öğeleri arşive düşürür.",
        .deleteKind: "Türü sil", .deleteKindFooter: "Yalnızca hiçbir bağlamın kullanmadığı tür silinebilir.",
        .kindDeleteConfirm: "“%@” türü silinsin mi?",
        .kindUsedBy: "Bu tür %d bağlamda kullanılıyor, bu yüzden duruyor:\n%@",
        .rolesFooter: "Rol, bir öğenin bağlamda ne işe yaradığını söyler. Yalnızca hiçbir bağlantının kullanmadığı rol silinebilir.",
        .relationFooter: "İlişki bir tarafta “A etiket B”, diğer tarafta “B karşı etiket A” diye okunur. Simetrik ilişki için karşı tarafı boş bırak.",
        .label: "Etiket", .inverse: "Karşı etiket",
        .indexing: "Taranıyor", .indexingItems: "Taranıyor · %@ öğe", .itemsCount: "%@ öğe",
        .estimating: "süre hesaplanıyor…", .remaining: "%@ kaldı", .syncing: "Eşitleniyor",
        .fewSeconds: "birkaç saniye", .aboutSeconds: "", .aboutMinutes: "", .aboutHours: "",
        .welcomeTitle: "Dosyalarına bir bağlam ver",
        .welcomeBody: "Bir veya daha fazla klasörü çalışma alanı yap. contextera onları indeksler; istediğin dosyayı, klasörü veya uygulamayı ait olduğu sorun, ihtiyaç ve fikre bağlarsın.",
        .chooseFolderTitle: "Bir klasör seç",
        .chooseFolderBody: "Bağlamsal dosya sistemini kurmak için bir kök klasör seç.",
        .chooseFolderHint: "Kenar çubuğundan Çalışma alanı ekle.",
        .addWorkspacePanel: "Çalışma alanı ekle",
        .addWorkspaceMessage: "contextera klasörü indeksler ve güncel tutar. Dosyalar taşınmaz ve değiştirilmez. iCloud Drive ve Google Drive klasörleri de buradan seçilebilir.",
        .addPanelButton: "Ekle",
        .linkToContexts: "Bağlamlara bağla…", .info: "Bilgi",
        .infoHelp: "Seçili öğenin bağlamlarını ve metadatasına bak",
        .rescanHelp: "Çalışma alanının tamamını yeniden tara",
        .emptyFolder: "Boş klasör", .enclosingFolder: "Üst klasör",
        .open: "Aç", .showContents: "İçeriği göster", .quickLook: "Hızlı Bakış",
        .noSelection: "Seçim yok", .noSelectionDetail: "Bağlamlarını ve metadatasını görmek için tek bir öğe seç.",
        .assets: "Öğeler",
        .noAssets: "Henüz öğe yok. Çalışma alanında öğe seçip Bağlamlara bağla’yı kullan.",
        .relationsSection: "İlişkiler",
        .noOtherContext: "Bunu bir bağlama bağlamak için önce başka bir bağlam oluştur.",
        .relationPlaceholder: "İlişki…", .choose: "Seç…",
        .metadata: "Metadata", .deleteContextButton: "Bağlamı sil…",
        .deleteContextMessage: "Bağları ve ilişkileri kalkar. Dosyalara dokunulmaz.",
        .newContextSection: "Yeni bağlam", .newRoleSection: "Yeni rol",
        .keepActive: "Bağlam kapanınca aktif kalsın",
        .contextsSection: "Bağlamlar", .notLinked: "Hiçbir bağlama bağlı değil.",
        .key: "Anahtar", .value: "Değer",
        .active: "Aktif", .archived: "Arşivlendi",
        .keepsActiveHelp: "Bağlam kapanınca aktif kalır",
        .archivesHelp: "Bağlam kapanınca arşive düşer",
        .missing: "Kayıp", .fileKind: "Tür", .state: "Durum", .size: "Boyut", .items: "Öğe",
        .modified: "Değiştirilme", .created: "Oluşturulma", .pathExtension: "Uzantı", .path: "Yol",
        .graphEmpty: "Henüz çizilecek bir şey yok",
        .graphEmptyDetail: "Bağlam oluştur ve öğeleri onlara bağla; ilişkileriyle birlikte burada görünürler.",
        .graphMap: "Tüm harita", .graphExplore: "Keşfet",
        .graphStart: "Başlamak için bir bağlam seç",
        .graphStartDetail: "Harita açtığın yerden büyür. Bir bağlama tıklayınca ona bağlı olanlar gelir.",
        .graphMore: "%d tanesini daha göster",
        .contextHelp: "%@ · %@. Açmak için çift tıkla.",
        .assetHelp: "%@. Açmak için çift tıkla.",
        .assetMissingHelp: "%@ (kayıp)",
        .closedMark: "kapalı",
        .stopScanning: "Taramayı durdur",
        .statuses: "Durumlar", .status: "Durum", .role: "Rol", .symbol: "Simge",
        .symbolPrompt: "SF Symbol adı, örn. lightbulb", .unknownSymbol: "Bilinmeyen simge adı",
        .moveUp: "Yukarı taşı", .moveDown: "Aşağı taşı", .deleteStatus: "Durumu sil",
        .deleteRole: "Rolü sil", .deleteRelation: "İlişki türünü sil",
        .whenCloses: "Bağlam kapanınca", .archive: "Arşivle", .keepActiveShort: "Aktif kalsın",
        .behaviorHelp: "Bağlam kapanınca öğeye ne olur",
        .title: "Başlık", .kind: "Tür", .relation: "İlişki", .context: "Bağlam",
        .titlePrompt: "Bu ne hakkında?",
        .linkHelp: "Seçili öğeleri bir veya daha fazla bağlama bağla",
        .stopHelp: "Taramayı durdur; önceki indeks durur",
        .missingHelp: "Son bilinen yerinde yok. Bağlamları duruyor.",
        .viewTree: "Ağaç", .viewTable: "Tablo", .viewGraph: "Graf", .viewForm: "Form",
        .save: "Kaydet", .columnName: "Sütun adı",
        .sets: "Kümeler", .setsAndContexts: "Kümeler ve bağlamlar", .newSet: "Yeni küme", .setDescription: "Açıklama",
        .viewDetails: "Detay görüntüle", .noMatches: "Eşleşme yok", .typeToSearch: "Bir ad yaz, ya da bir küme veya bağlam seç",
        .includeDescendants: "Klasörlerin altındakileri de dahil et",
        .includeContentsHelp: "Altındakiler kendi şablonlarını korur. Bu şablon yanlarına eklenir; doldurulmuş değerlerin üzerine yazılmaz. Kapatmak kopyalamayı durdurur, kopyalanmış olanı silmez.",
        .addToSet: "Kümeye ekle",
        .relateFiles: "Bir öğeyle ilişkilendir", .relateSets: "Bir kümeyle ilişkilendir",
        .newChildContext: "İçine bağlam", .newChildSet: "İçine küme",
        .removeFromSet: "Kümeden çıkar",
        .searchFiles: "Öğe bul", .structureEmpty: "Henüz bir şey yok",
        .fileNotInWorkspace: "Çalışma alanında değil",
        .back: "Geri", .forward: "İleri", .goToItem: "Bulunduğu yeri aç",
        .relationNote: "Açıklama", .object: "Öğe", .noObjectSelected: "Seçilmedi",
        .lookIn: "Şurada ara", .allWorkspaces: "Tüm çalışma alanları",
        .icon: "İkon", .chooseIcon: "İkon seç", .iconFromFile: "Dosyadan seç…", .clearIcon: "İkonu kaldır",
        .contextNotFound: "Bağlam bulunamadı", .renameWorkspaceTitle: "Çalışma alanını yeniden adlandır",
        .removeRelation: "İlişkiyi kaldır",
        .oneItem: "1 öğe", .unlink: "Bağı kaldır",
        .deleteNamed: "“%@” silinsin mi?",
        .folder: "Klasör", .document: "Belge",
        .features: "Özellikler", .templates: "Şablonlar", .newTemplate: "Yeni şablon",
        .noFeatureTemplates: "Henüz şablon yok. Ayarlardan oluştur.",
        .noTemplatesYet: "Henüz şablon yok",
        .addTemplate: "Şablon ekle", .template: "Şablon", .field: "Alan",
        .addField: "Alan ekle", .deleteField: "Alanı sil", .deleteTemplate: "Şablonu sil",
        .fieldType: "Tip", .required: "Zorunlu", .options: "Seçenekler", .multiple: "Çoklu",
        .columns: "Sütunlar", .addColumn: "Sütun ekle", .addOption: "Seçenek ekle", .addRow: "Satır ekle",
        .typeText: "Metin", .typeNumber: "Sayı", .typeDate: "Tarih", .typeList: "Liste", .typeTable: "Tablo",
        .setDate: "Tarih koy", .clearValue: "Temizle",
        .featuresHint: "Şablon bir alan kümesidir. Bağlamda, tanımda veya dosyada seçilir.",
        .listNeedsOption: "Listenin en az bir seçeneği olmalı.",
        .tableNeedsColumn: "Tablonun en az bir sütunu olmalı.",
        .featureUsedTitle: "%d yerde kullanılıyor",
        .featureUsedMessage: "Hepsinden kaldır, ya da yerinde kalsın.",
        .removeFromAll: "Hepsinden kaldır", .keepAsIs: "Kalsın"
    ]
}

extension AppView {
    func title(_ language: AppLanguage) -> String {
        switch self {
        case .tree: return L10n.text(.viewTree, language)
        case .table: return L10n.text(.viewTable, language)
        case .graph: return L10n.text(.viewGraph, language)
        case .form: return L10n.text(.viewForm, language)
        }
    }
}

extension AppModel {
    func t(_ key: L10n.Key) -> String { L10n.text(key, language) }
    func say(_ raw: String) -> String { L10n.message(raw, language) }
}

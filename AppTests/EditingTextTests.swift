import Testing

@testable import Rubis_Music

/// Space/←/→ гасятся только пока пользователь реально набирает текст.
struct EditingTextTests {
    @Test func emptyFocusedSearchIsNotEditing() {
        #expect(!AppEnvironment.isEditingText(searchFocused: true, searchText: "", renaming: false))
    }

    @Test func queryInFocusedSearchIsEditing() {
        #expect(
            AppEnvironment.isEditingText(searchFocused: true, searchText: "miles", renaming: false))
    }

    @Test func unfocusedSearchIsNotEditing() {
        #expect(
            !AppEnvironment.isEditingText(
                searchFocused: false, searchText: "miles", renaming: false))
    }

    @Test func renamingIsEditing() {
        #expect(AppEnvironment.isEditingText(searchFocused: false, searchText: "", renaming: true))
    }
}

//
//  GrocyViewModel+SaveUser.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// What the user form edits, saved by `GrocyViewModel.saveUser(_:existing:editsOwnProfile:)`.
struct UserDraft {
    var username: String
    var firstName: String
    var lastName: String
    /// Empty keeps the current password of an existing user.
    var password: String
    /// A newly chosen picture as JPEG.
    var newPictureData: Data?
    /// Removes the saved picture.
    var removesPicture: Bool
    var userfieldChanges: UserfieldChanges
}

extension GrocyViewModel {
    /// The users' userfields entity.
    static let userUserfieldEntity = "users"

    /// Creates or edits a user: uploads a new picture, saves the user, removes the replaced picture, saves the userfields
    /// and reloads the users.
    /// - Parameters:
    ///   - existing: The user that's edited, `nil` for a new one.
    ///   - editsOwnProfile: Reloads only the current user, because listing all users needs USERS_READ.
    /// - Throws: When the picture, the user or the userfields couldn't be saved. A picture uploaded for a user that then
    ///   couldn't be saved is removed again, so no file is left behind.
    func saveUser(_ draft: UserDraft, existing: GrocyUser?, editsOwnProfile: Bool) async throws {
        let savedPictureFileName = existing?.pictureFileName.flatMap { $0.isEmpty ? nil : $0 }
        // The picture first, so the user never points at a file that failed to upload.
        var pictureFileName = draft.removesPicture ? nil : savedPictureFileName
        var uploadedPictureFileName: String?
        if let newPictureData = draft.newPictureData {
            let fileName = "\(UUID().uuidString)_\(draft.username.cleanedFileName).jpg"
            try await uploadUserPicture(jpegData: newPictureData, fileName: fileName)
            pictureFileName = fileName
            uploadedPictureFileName = fileName
        }

        let userID: Int?
        do {
            if let existing {
                let userPost = GrocyUserPOST(
                    id: existing.id,
                    username: draft.username,
                    firstName: draft.firstName,
                    lastName: draft.lastName,
                    password: draft.password,
                    pictureFileName: pictureFileName,
                    rowCreatedTimestamp: existing.rowCreatedTimestamp
                )
                try await putUser(id: existing.id, user: userPost)
                GrocyLogger.info("Editing user was successful.")
                userID = existing.id
            } else {
                let userPost = GrocyUserPOST(
                    id: getNewUserID(),
                    username: draft.username,
                    firstName: draft.firstName,
                    lastName: draft.lastName,
                    password: draft.password,
                    pictureFileName: pictureFileName,
                    rowCreatedTimestamp: Date()
                )
                try await postUser(user: userPost)
                GrocyLogger.info("Creating user was successful.")
                userID = try await self.userID(username: draft.username)
            }
        } catch {
            if let uploadedPictureFileName {
                try? await deleteUserPicture(fileName: uploadedPictureFileName)
            }
            throw error
        }

        if let savedPictureFileName, savedPictureFileName != pictureFileName {
            do {
                try await deleteUserPicture(fileName: savedPictureFileName)
            } catch {
                GrocyLogger.warning("Deleting the replaced user picture failed. \(error)")
            }
        }
        if let userID {
            try await saveUserfields(entity: Self.userUserfieldEntity, objectID: userID, changes: draft.userfieldChanges)
        }
        await reloadUsers(includingAllUsers: !editsOwnProfile)
    }
}

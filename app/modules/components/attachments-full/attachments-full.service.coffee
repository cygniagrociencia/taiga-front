###
# This source code is licensed under the terms of the
# GNU Affero General Public License found in the LICENSE file in
# the root directory of this source tree.
#
# Copyright (c) 2021-present Kaleidos INC
###

class AttachmentsFullService extends taiga.Service
    @.$inject = [
        "tgAttachmentsService",
        "$rootScope",
        "$q"
    ]

    constructor: (@attachmentsService, @rootScope, @q) ->
        @._attachments = Immutable.List()
        @._deprecatedsCount = 0
        @._attachmentsVisible = Immutable.List()
        @._deprecatedsVisible = false
        @._uploadingAttachments = Immutable.List()
        @.types = @attachmentsService.types

        taiga.defineImmutableProperty @, 'attachments', () => return @._attachments
        taiga.defineImmutableProperty @, 'deprecatedsCount', () => return @._deprecatedsCount
        taiga.defineImmutableProperty @, 'attachmentsVisible', () => return @._attachmentsVisible
        taiga.defineImmutableProperty @, 'deprecatedsVisible', () => return @._deprecatedsVisible

    toggleDeprecatedsVisible: () ->
        @._deprecatedsVisible = !@._deprecatedsVisible
        @.regenerate()

    regenerate: () ->
        @._attachments = @._attachments.sortBy ((attachment) -> attachment.getIn(['file', 'name'])),
                                                taiga.compareAttachmentNames
        @._deprecatedsCount = @._attachments.count (it) -> it.getIn(['file', 'is_deprecated'])

        if @._deprecatedsVisible
            @._attachmentsVisible = @._attachments
        else
            @._attachmentsVisible = @._attachments.filter (it) -> !it.getIn(['file', 'is_deprecated'])

        if @._uploadingAttachments.size
            @._attachmentsVisible = @._attachmentsVisible.concat(@._uploadingAttachments).sortBy(
                ((entry) -> entry.get('upload')?.name || entry.getIn(['file', 'name'])),
                taiga.compareAttachmentNames)

    addAttachment: (projectId, objId, type, file, editable = true, comment = false) ->
        promise = @q (resolve, reject) =>
            if @attachmentsService.validate(file)
                pending = Immutable.Map({upload: file, uploadId: _.uniqueId('upload-')})
                @._uploadingAttachments = @._uploadingAttachments.push(pending)
                @.regenerate()

                removePending = => @._uploadingAttachments = @._uploadingAttachments.filter (entry) -> entry != pending

                uploadPromise = @attachmentsService.upload(file, objId, projectId, type, comment)
                uploadPromise.then (uploadedFile) =>
                    removePending()

                    attachment = Immutable.Map()
                    attachment = attachment.merge({
                        file: uploadedFile,
                        editable: editable,
                        loading: false,
                        from_comment: comment
                    })

                    @._attachments = @._attachments.push(attachment)
                    @.regenerate()
                    @rootScope.$broadcast("attachment:create")
                    resolve(attachment)
                , (error) =>
                    removePending()
                    @.regenerate()
                    reject(error)
            else
                reject(new Error(file))

        return promise

    loadAttachments: (type, objId, projectId)->
        @attachmentsService.list(type, objId, projectId).then (files) =>
            @._attachments = files.map (file) ->
                attachment = Immutable.Map()

                return attachment.merge({
                    loading: false,
                    editable: false,
                    file: file
                })

            @.regenerate()
            @rootScope.$broadcast("attachments:loaded", @._attachments)

    deleteAttachment: (toDeleteAttachment, type) ->
        id = toDeleteAttachment.getIn(['file', 'id'])
        onSuccess = () =>
            @._attachments = @._attachments.filter (attachment) -> attachment.getIn(['file', 'id']) != id

            @.regenerate()

        return @attachmentsService.delete(type, id).then(onSuccess)

    updateAttachment: (toUpdateAttachment, type) ->
        id = toUpdateAttachment.getIn(['file', 'id'])
        oldAttachment = @._attachments.find (attachment) -> attachment.getIn(['file', 'id']) == id
        return if !oldAttachment

        patch = taiga.patch(oldAttachment.get('file'), toUpdateAttachment.get('file'))

        if toUpdateAttachment.get('loading')
            @.setAttachment(toUpdateAttachment)
        else
            if _.isEmpty(patch)
                @.setAttachment(toUpdateAttachment)
            else
                return @attachmentsService.patch(id, type, patch).then () =>
                    @.setAttachment(toUpdateAttachment)

    setAttachment: (toUpdateAttachment) ->
        id = toUpdateAttachment.getIn(['file', 'id'])
        index = @._attachments.findIndex (attachment) -> attachment.getIn(['file', 'id']) == id
        return if index == -1
        @._attachments = @._attachments.set(index, toUpdateAttachment)

        @.regenerate()


angular.module("taigaComponents").service("tgAttachmentsFullService", AttachmentsFullService)

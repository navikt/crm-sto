import { LightningElement, api } from 'lwc';
import getThreadView from '@salesforce/apex/stoThreadView.getThreadView';
import markAsRead from '@salesforce/apex/stoThreadView.markAsRead';
import createThreadMessage from '@salesforce/apex/CRM_MessageHelperExperience.createThreadMessage';
import closeThread from '@salesforce/apex/stoHelperClass.closeThread';
import getCloseIntent from '@salesforce/apex/stoHelperClass.getCloseIntent';
import { resolveNavUrls } from 'c/navUrl';

export default class CommunityThreadViewer extends LightningElement {
    @api recordId;
    @api openAlertText;
    @api maxLength;
    @api overrideValidation = false;
    @api errorList = { title: '', errors: [] };
    @api logAmplitudeEvent = false;

    skrivTilOssUrl = resolveNavUrls('https://www.nav.no/skriv-til-oss');
    buttonDisabled = false;
    isSending = false;
    messageValue;
    thread;
    messageGroups;
    showSpinner = false;
    showCloseButton = false;
    referrer;
    replyContext;
    replyContextError;

    @api
    get viewData() {
        return this._viewData;
    }

    set viewData(value) {
        this.applyViewData(value);
    }

    applyViewData(value) {
        this._viewData = value;
        this.thread = value?.thread;
        this.messageGroups = value?.messageGroups;
        this.replyContext = value?.replyContext;
        this.replyContextError = undefined;
        if (this.isConnected) {
            this.updateCloseIntent();
        }
    }

    async refreshThread() {
        try {
            this.applyViewData(await getThreadView({ recordId: this.recordId }));
        } catch (error) {
            this.applyViewData(undefined);
            this.replyContextError = 'Vi kunne ikke hente samtalen. Oppdater siden og prøv på nytt.';
            throw error;
        }
    }

    connectedCallback() {
        this.referrer = document.referrer.toLowerCase();
        markAsRead({ recordId: this.recordId }).catch((error) => {
            console.error('Could not mark thread as read:', error);
        });
        this.updateCloseIntent();
    }

    async updateCloseIntent() {
        const thread = this.thread;
        const category = this.category;
        this.showCloseButton = false;
        if (!category) return;

        try {
            const closeIntent = await getCloseIntent({ category });
            if (thread !== this.thread || !this.isConnected) return;
            this.showCloseButton = Boolean(
                closeIntent && this.referrer.includes(`skriv-til-oss?category=${category.toLowerCase()}`)
            );
        } catch (error) {
            console.error('Problem on getting close intent: ', JSON.stringify(error));
        }
    }

    renderedCallback() {
        if (this.showSpinner) {
            this.template.querySelector('c-ds-loader')?.focus();
        }
    }

    /**
     * Blanks out all text fields and refreshes the messages.
     * @Author lars Petter Johnsen
     */
    handlesuccess() {
        const textBoks = this.template.querySelector('c-ds-textarea');
        textBoks.clearText();
        return this.refreshThread();
    }

    handleMessageFailed() {
        this.buttonDisabled = true;
        this.refreshThread().catch((error) => {
            console.error('Problem refreshing thread:', error);
        });
        // eslint-disable-next-line @lwc/lwc/no-api-reassignments
        this.errorList = {
            title: 'Denne samtalen har blitt avsluttet.',
            errors: [
                {
                    Id: 1,
                    EventItem: '',
                    Text: resolveNavUrls(
                        'Vil du <a href="https://www.nav.no/skriv-til-oss" target="_self">sende en ny melding</a>, kan du gjøre det her. Husk å kopiere det du har skrevet.'
                    )
                }
            ]
        };
        let errorSummary = this.template.querySelector('.errorSummary');
        errorSummary.focusHeader();
    }

    async createMessage(validation) {
        if (!this.canReply || this.isSending) return;
        if (!validation) {
            this.buttonDisabled = false;
            return;
        }

        this.isSending = true;
        this.buttonDisabled = true;
        try {
            const result = await createThreadMessage({ threadId: this.recordId, messageText: this.messageValue });
            if (result) {
                await this.handlesuccess();
                this.buttonDisabled = false;
            } else {
                this.handleMessageFailed();
            }
        } catch (error) {
            console.error('Problem sending message: ', error);
            this.buttonDisabled = false;
            this.template.querySelector('c-alertdialog').showModal();
        } finally {
            this.isSending = false;
        }
    }

    get canReply() {
        return this.replyContext?.canReply === true;
    }

    get showReadOnlyNotice() {
        return this.closed === false && this.replyContext?.canReply === false;
    }

    get representationLabel() {
        const context = this.replyContext;
        if (context?.representedLabel) {
            return context.representedLabel;
        }
        if (
            context?.canReply === false &&
            context.wasStartedOnBehalfOfOwner === true &&
            context.senderName &&
            context.representedName
        ) {
            return `${context.senderName} på vegne av ${context.representedName}`;
        }
        return '';
    }

    handleSendButtonClick() {
        if (!this.canReply || this.buttonDisabled || this.isSending) return;
        this.buttonDisabled = true;
        // Sending out event to parent to handle any needed validation
        if (this.overrideValidation) {
            const validationEvent = new CustomEvent('validationevent', {
                message: this.messageValue,
                maxLength: this.maxLength
            });
            this.dispatchEvent(validationEvent);
        } else {
            // Using default validation
            this.createMessage(this.valid());
        }

        if (this.logAmplitudeEvent) {
            this.dispatchEvent(new CustomEvent('logevent'));
        }
    }

    valid() {
        // This function will never run of errorList is defined from parent with overrideValidation
        // eslint-disable-next-line @lwc/lwc/no-api-reassignments
        this.errorList = { title: 'For å sende melding må du rette følgende:', errors: [] };
        if (!this.messageValue || this.messageValue.length == null) {
            this.errorList.errors.push({ Id: 1, EventItem: '.inputTextbox', Text: 'Tekstboksen kan ikke være tom.' });
        } else if (this.maxLength !== 0 && this.maxLength != null && this.messageValue.length > this.maxLength) {
            this.errorList.errors.push({
                Id: 2,
                EventItem: '.inputTextbox',
                Text: 'Det er for mange tegn i tekstboksen.'
            });
        } else {
            return true;
        }
        let errorSummary = this.template.querySelector('.errorSummary');
        errorSummary.focusHeader();
        return false;
    }

    handleTextChange(event) {
        this.messageValue = event.detail;
    }

    handleErrorClick(event) {
        let item = this.template.querySelector(event.detail);
        item.focus();
    }

    handleClick() {
        if (!this.canReply) return;
        this.refs.childRef.openModal();
    }

    handleCloseThread() {
        if (!this.canReply) return;
        this.refs.childRef.closeModal();
        this.showSpinner = true;
        closeThread({ id: this.recordId })
            .then(() => {
                return this.refreshThread();
            })
            .then(() => {
                this.showSpinner = false;
                this.showCloseButton = false;
                window.location.reload();
            })
            .catch((err) => {
                console.error(err);
                this.showSpinner = false;
                this.template.querySelector('c-alertdialog').showModal();
            });
    }

    get threadType() {
        return this.thread?.CRM_Type__c;
    }

    get isSTO() {
        return this.threadType === 'STO' || this.threadType === 'STB';
    }

    get showOpenWarning() {
        if (this.openAlertText) {
            return !this.isSTO;
        }
        return false;
    }

    get name() {
        return this.thread?.STO_ExternalName__c;
    }

    get closed() {
        return this.thread?.CRM_Is_Closed__c;
    }

    get showClosedText() {
        return this.closed && !this.isSTO;
    }

    get inboxTheme() {
        const name = this.name;
        if (!name) return '';
        const parts = name.split('-');
        return parts[0].trim();
    }

    get inboxType() {
        const name = this.name;
        if (!name) return '';
        const dashIndex = name.indexOf('-');
        const colonIndex = name.indexOf(':');

        if (dashIndex !== -1 && colonIndex !== -1 && colonIndex > dashIndex) {
            return name.substring(dashIndex + 1, colonIndex).trim();
        } else if (dashIndex !== -1 && (colonIndex === -1 || colonIndex < dashIndex)) {
            return name.substring(dashIndex + 1).trim();
        }
        return name.trim();
    }

    get category() {
        return this.thread?.STO_Category__c;
    }

    get isWritingForChild() {
        return this.replyContext?.isWritingForChild === true;
    }

    // TODO(backend-ready): Preserve both readability and session-loss notices with perspective-correct wording.
    get descriptionTextArea() {
        const description =
            'Teksten lagres ikke automatisk. Hvis du er på denne siden i mer enn 30 minutter, kan du bli logget ut og miste det du har skrevet.';
        if (this.isWritingForChild) {
            return `Personen du sender melding på vegne av kan lese meldingen i fremtiden. Hvis en annen person har foreldreansvar, vil den personen kunne lese meldingene også. ${description}`;
        }
        if (this.replyContext?.wasStartedOnBehalfOfOwner === true) {
            return `Denne samtalen ble startet på vegne av deg. Hvis noen har foreldreansvar for deg, kan de også lese meldingene. ${description}`;
        }
        return description;
    }
}

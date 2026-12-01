import { createElement } from 'lwc';
import { setImmediate } from 'timers';
import NksViewThread from 'c/nksViewThread';
import CommunityThreadViewer from 'c/communityThreadViewer';
import { CurrentPageReference } from 'lightning/navigation';
import getThreadView from '@salesforce/apex/stoThreadView.getThreadView';
import createThreadMessage from '@salesforce/apex/CRM_MessageHelperExperience.createThreadMessage';
import getCloseIntent from '@salesforce/apex/stoHelperClass.getCloseIntent';

jest.mock('@salesforce/apex/CRM_MessageHelperExperience.createThreadMessage', () => ({ default: jest.fn() }), {
    virtual: true
});

jest.mock('@salesforce/apex/stoThreadView.getThreadView', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/stoThreadView.markAsRead', () => ({ default: jest.fn().mockResolvedValue() }), {
    virtual: true
});
jest.mock('@salesforce/apex/stoHelperClass.getCloseIntent', () => ({ default: jest.fn().mockResolvedValue(false) }), {
    virtual: true
});
jest.mock('@salesforce/apex/stoHelperClass.closeThread', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/CRM_MessageHelperExperience.createThreadMessage', () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock('@salesforce/community/basePath', () => ({ default: '/s' }), { virtual: true });
jest.mock('c/navUrl', () => ({ resolveNavUrls: (url) => url }), { virtual: true });
jest.mock(
    'c/inboxAmplitude',
    () => ({
        AnalyticsEvents: {},
        logButtonEvent: jest.fn(),
        setDecoratorParams: jest.fn(),
        getComponentName: jest.fn()
    }),
    { virtual: true }
);

const flushPromises = () => new Promise((resolve) => setImmediate(resolve));
const view = (id) => ({
    thread: { Id: id, CRM_Thread_Type__c: 'STO', CRM_Is_Closed__c: false },
    messageGroups: [{ type: 'group', blockId: 'message', groupMessages: [] }],
    replyContext: { canReply: false }
});

function render() {
    const element = createElement('c-nks-view-thread', { is: NksViewThread });
    element.threadType = 'STO';
    document.body.appendChild(element);
    return element;
}

describe('authorized thread viewing', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('does not render a viewer before authorization and supplies authorized messages afterwards', async () => {
        let resolve;
        getThreadView.mockReturnValue(new Promise((done) => (resolve = done)));
        const element = render();
        CurrentPageReference.emit({ state: { samtale: 'child-thread' } });
        await flushPromises();
        expect(element.shadowRoot.querySelector('c-community-thread-viewer')).toBeNull();
        expect(getThreadView).toHaveBeenCalledWith({ recordId: 'child-thread' });
        resolve(view('child-thread'));
        await flushPromises();
        const viewer = element.shadowRoot.querySelector('c-community-thread-viewer');
        expect(viewer.recordId).toBe('child-thread');
        expect(viewer.viewData).toEqual(view('child-thread'));
        expect(viewer.shadowRoot.querySelector('c-community-message-container').messageGroups).toEqual(
            view('child-thread').messageGroups
        );
    });

    it('shows an error and removes the previous thread when authorization fails', async () => {
        const error = jest.spyOn(console, 'error').mockImplementation(() => {});
        try {
            getThreadView.mockResolvedValueOnce(view('own-thread'));
            const element = render();
            CurrentPageReference.emit({ state: { samtale: 'own-thread' } });
            await flushPromises();
            expect(element.shadowRoot.querySelector('c-community-thread-viewer')).not.toBeNull();
            getThreadView.mockRejectedValueOnce(new Error('Relation denied'));
            CurrentPageReference.emit({ state: { samtale: 'unrelated-thread' } });
            await flushPromises();
            expect(element.shadowRoot.querySelector('c-community-thread-viewer')).toBeNull();
            expect(element.shadowRoot.querySelector('.load-error')).not.toBeNull();
        } finally {
            error.mockRestore();
        }
    });

    it('ignores a stale response after navigation to another thread', async () => {
        let resolveFirst;
        getThreadView.mockReturnValueOnce(new Promise((done) => (resolveFirst = done)));
        getThreadView.mockResolvedValueOnce(view('second-thread'));
        const element = render();
        CurrentPageReference.emit({ state: { samtale: 'first-thread' } });
        await flushPromises();
        CurrentPageReference.emit({ state: { samtale: 'second-thread' } });
        await flushPromises();
        resolveFirst(view('first-thread'));
        await flushPromises();
        expect(element.shadowRoot.querySelector('c-community-thread-viewer').viewData.thread.Id).toBe('second-thread');
    });

    it('reverifies access and refreshes the authorized data after sending a reply', async () => {
        const initial = { ...view('own-thread'), replyContext: { canReply: true } };
        const updated = view('own-thread');
        getThreadView.mockResolvedValueOnce(initial).mockResolvedValueOnce(updated);
        createThreadMessage.mockResolvedValueOnce(true);
        const element = render();
        CurrentPageReference.emit({ state: { samtale: 'own-thread' } });
        await flushPromises();
        const viewer = element.shadowRoot.querySelector('c-community-thread-viewer');
        viewer.shadowRoot.querySelector('c-ds-textarea').clearText = jest.fn();
        viewer.shadowRoot
            .querySelector('c-ds-textarea')
            .dispatchEvent(new CustomEvent('textchanged', { detail: 'A reply' }));
        viewer.shadowRoot.querySelector('button[type="submit"]').click();
        await flushPromises();
        expect(createThreadMessage).toHaveBeenCalledWith({ threadId: 'own-thread', messageText: 'A reply' });
        expect(getThreadView).toHaveBeenCalledTimes(2);
        expect(viewer.viewData).toEqual(updated);
        expect(viewer.shadowRoot.querySelector('c-ds-textarea')).toBeNull();
    });
});

describe('thread close intent', () => {
    let referrer;

    beforeEach(() => {
        referrer = jest
            .spyOn(document, 'referrer', 'get')
            .mockReturnValue('https://www.nav.no/skriv-til-oss?category=arbeid');
    });

    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        referrer.mockRestore();
        jest.clearAllMocks();
    });

    it.each(['before', 'after'])('loads close intent when thread data arrives %s connection', async (timing) => {
        getCloseIntent.mockResolvedValueOnce(true);
        const element = createElement('c-community-thread-viewer', { is: CommunityThreadViewer });
        element.recordId = 'own-thread';
        const data = {
            ...view('own-thread'),
            thread: { ...view('own-thread').thread, STO_Category__c: 'Arbeid' },
            replyContext: { canReply: true }
        };
        if (timing === 'before') {
            element.viewData = data;
        }
        document.body.appendChild(element);
        expect(getCloseIntent).toHaveBeenCalledTimes(timing === 'before' ? 1 : 0);
        if (timing === 'after') {
            element.viewData = data;
        }
        await flushPromises();
        expect(getCloseIntent).toHaveBeenCalledTimes(1);
        expect(getCloseIntent).toHaveBeenCalledWith({ category: 'Arbeid' });
        expect(element.shadowRoot.querySelector('.close-button')).not.toBeNull();
    });

    it('ignores a close-intent response for a previous thread', async () => {
        let resolve;
        getCloseIntent.mockReturnValueOnce(new Promise((done) => (resolve = done)));
        const element = createElement('c-community-thread-viewer', { is: CommunityThreadViewer });
        element.recordId = 'own-thread';
        element.viewData = {
            ...view('own-thread'),
            thread: { ...view('own-thread').thread, STO_Category__c: 'Arbeid' },
            replyContext: { canReply: true }
        };
        document.body.appendChild(element);
        element.viewData = { ...view('other-thread'), replyContext: { canReply: true } };
        resolve(true);
        await flushPromises();
        expect(element.shadowRoot.querySelector('.close-button')).toBeNull();
    });
});

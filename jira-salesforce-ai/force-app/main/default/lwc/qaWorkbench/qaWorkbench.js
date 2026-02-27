import { LightningElement, api, track } from 'lwc';
// UPDATED IMPORTS (New Controller Name)
import getRequirement from '@salesforce/apex/JiraQAController.getRequirement';
import approveTesterDesign from '@salesforce/apex/JiraQAController.approveTesterDesign';
// AI Service remains the same
import askTester from '@salesforce/apex/OpenAIService.askTester';

import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';

export default class QaWorkbench extends LightningElement {
    @api recordId;
    @track record;
    @track testerPrompt = '';
    @track aiResponse = ''; 
    @track loading = false;
    @track error;
    @track showFullDescription = false;

    connectedCallback() { this.loadRecord(); }

    get isLocked() { 
        return !this.record || this.record.TA_Status__c !== 'Approved'; 
    }

    get descriptionToggleLabel() { return this.showFullDescription ? 'Less' : 'More'; }

    loadRecord() {
        this.loading = true;
        getRequirement({ recId: this.recordId })
            .then(res => {
                this.record = res;
                this.testerPrompt = res.Tester_Prompt__c || ''; 
                this.aiResponse = res.Tester_Response__c || '';
                this.loading = false;
            })
            .catch(err => {
                this.loading = false;
                this.handleError(err);
            });
    }

    toggleDescription() { this.showFullDescription = !this.showFullDescription; }
    handlePromptChange(evt) { this.testerPrompt = evt.target.value; }
    handleResponseChange(evt) { this.aiResponse = evt.target.value; }

    async handleAskAI() {
        if (!this.testerPrompt) {
            this.showToast('Validation', 'Please enter instructions.', 'warning');
            return;
        }
        
        this.loading = true;
        try {
            const answer = await askTester({ 
                jiraReqId: this.recordId, 
                testerPrompt: this.testerPrompt 
            });
            this.aiResponse = answer || '';
            this.showToast('Success', 'Test cases generated.', 'success');
        } catch (err) {
            this.handleError(err);
        } finally {
            this.loading = false;
        }
    }

    async handleApprove() {
        if (!this.aiResponse) {
             this.showToast('Validation', 'Test Plan is empty.', 'error');
             return;
        }
        if (!confirm('Approve Test Plan?')) return;
        
        this.loading = true;
        try {
            await approveTesterDesign({ 
                recId: this.recordId, 
                aiResponse: this.aiResponse, 
                prompt: this.testerPrompt 
            });
            
            getRecordNotifyChange([{recordId: this.recordId}]);
            this.showToast('Success', 'Test Plan Approved.', 'success');
            this.loadRecord();
        } catch (err) {
            this.handleError(err);
        } finally {
            this.loading = false;
        }
    }

    handleError(err) {
        console.error(err);
        let msg = 'Unknown Error';
        if (err.body && err.body.message) msg = err.body.message;
        else if (err.message) msg = err.message;
        else msg = JSON.stringify(err);
        this.error = msg;
        this.showToast('Error', msg, 'error');
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
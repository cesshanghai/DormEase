<?php

namespace App\Notifications;

use App\Models\TenantApplication;
use Illuminate\Notifications\Messages\MailMessage;
use Illuminate\Notifications\Notification;

/**
 * Emailed to an applicant (only if they gave an email) when the admin
 * approves or rejects their tenant application. Sent on-demand, the
 * applicant has no user account yet.
 */
class TenantApplicationReviewed extends Notification
{
    public function __construct(private TenantApplication $application, private ?string $username = null, private ?string $tempPassword = null)
    {
    }

    public function via(object $notifiable): array
    {
        return ['mail'];
    }

    public function toMail(object $notifiable): MailMessage
    {
        $a = $this->application;
        // Always built from APP_URL (not from the admin's browser address), so the link works on the applicant's phone.
        $baseUrl = rtrim(config('app.url'), '/');

        if ($a->status === 'approved') {
            $mail = (new MailMessage)
                ->subject('Your DormEase application was approved')
                ->greeting("Hi {$a->first_name},")
                ->line('Good news! Your tenant application has been approved and your tenant account is ready.')
                ->line('Your login details:')
                ->line("Username: {$this->username}")
                ->line("Temporary password: {$this->tempPassword}")
                ->action('Log in to DormEase', $baseUrl . '/login')
                ->line('You will be asked to set your own password the first time you log in.')
                ->line('Please proceed to the dormitory to sign your contract and complete your move-in. Bring a valid ID.')
                ->line("Your reference number: {$a->reference}");

            return $mail;
        }

        $mail = (new MailMessage)
            ->subject('Update on your DormEase application')
            ->greeting("Hi {$a->first_name},")
            ->line('Thank you for applying. Unfortunately, we are unable to approve your application at this time.');

        if ($a->admin_remarks) {
            $mail->line("Note from management: {$a->admin_remarks}");
        }

        return $mail
            ->line("Your reference number: {$a->reference}")
            ->line('You may visit or contact the dormitory if you have questions.');
    }
}
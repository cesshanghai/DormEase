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
    public function __construct(private TenantApplication $application)
    {
    }

    public function via(object $notifiable): array
    {
        return ['mail'];
    }

    public function toMail(object $notifiable): MailMessage
    {
        $a = $this->application;
        $trackUrl = url('/portal/apply/status?' . http_build_query(['reference' => $a->reference]));

        if ($a->status === 'approved') {
            return (new MailMessage)
                ->subject('Your DormEase application was approved')
                ->greeting("Hi {$a->first_name},")
                ->line('Good news! Your tenant application has been approved.')
                ->line('You can now proceed to the dormitory to sign your contract and complete your move-in.')
                ->line("Your reference number: {$a->reference}")
                ->line($a->username ? "You can log in with your username: {$a->username} and the password you created." : '')
                ->action('View application status', $trackUrl)
                ->line('Please bring a valid ID.');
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
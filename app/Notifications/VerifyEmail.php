<?php

namespace App\Notifications;

use Carbon\Carbon;
use Illuminate\Bus\Queueable;
use Illuminate\Support\Facades\URL;
use Illuminate\Notifications\Notification;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Notifications\Messages\MailMessage;

class VerifyEmail extends Notification
{
    use Queueable;

    /**
     * Create a new notification instance.
     */
    public function __construct()
    {
        //
    }

    /**
     * Get the notification's delivery channels.
     *
     * @return array<int, string>
     */
    public function via(object $notifiable): array
    {
        return ['mail'];
    }

    
    public function verificationUrl($notifiable)
{
    return URL::temporarySignedRoute(
        'verification.verify', // Name of the email verification route
        Carbon::now()->addMinutes(config('auth.verification.expire', 60)), // Expiration time
        [
            'id' => $notifiable->getKey(), // User's ID
            'hash' => sha1($notifiable->getEmailForVerification()), // Email hash
        ]
    );
}

    public function toMail($notifiable)
    {
        $verificationUrl = $this->verificationUrl($notifiable);

        return (new MailMessage)
            ->subject('Welcome to the BlockBond family🎉 - Please Verify Your Email')
            ->greeting('Hello ' . $notifiable->first_name . '!🙌')
            ->line("We're excited to have you with us. To get started, simply hit the button below to verify your email and unlock all the awesome features we have in store for you. 🔓✨")
            ->action('Verify Email Address', $verificationUrl)
            ->line("If you didn’t sign up, no worries—just ignore this email, there's nothing for you to do. 😊")
            ->salutation('Cheers, The BlockBond Team');
    }

    /**
     * Get the array representation of the notification.
     *
     * @return array<string, mixed>
     */
    public function toArray(object $notifiable): array
    {
        return [
            //
        ];
    }
}

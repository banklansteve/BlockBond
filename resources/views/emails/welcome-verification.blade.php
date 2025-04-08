@component('mail::message')
# Welcome to {{ config('app.name') }}

Dear {{ $user->first_name }},

Thank you for joining BlockBond! We're excited to have you on board.
Please verify your email by clicking the button below.

@component('mail::button', ['url' => route('verification.notice')])
Verify Email
@endcomponent

If you did not create an account, no further action is required.

Thanks,<br>
The {{ config('app.name') }} Team


@component('mail::footer')
© {{ date('Y') }}  {{ config('app.name') }}.  All rights reserved.
@endcomponent

@endcomponent

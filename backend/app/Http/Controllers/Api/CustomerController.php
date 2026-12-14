<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Customer;
use Illuminate\Http\Request;

class CustomerController extends Controller
{
    private const CIPHER = 'AES-256-CBC';

    private function encryptPhone(?string $plainPhone): ?string
    {
        if ($plainPhone === null || $plainPhone === '') {
            return null;
        }

        $key = (string) config('app.aes_secret_key');
        $ivLength = openssl_cipher_iv_length(self::CIPHER);
        $iv = random_bytes($ivLength);
        $cipherText = openssl_encrypt($plainPhone, self::CIPHER, $key, OPENSSL_RAW_DATA, $iv);

        return $iv . $cipherText;
    }

    private function decryptPhone(?string $encryptedBinary): ?string
    {
        if ($encryptedBinary === null || $encryptedBinary === '') {
            return null;
        }

        $key = (string) config('app.aes_secret_key');
        $ivLength = openssl_cipher_iv_length(self::CIPHER);

        if (strlen($encryptedBinary) <= $ivLength) {
            return null;
        }

        $iv = substr($encryptedBinary, 0, $ivLength);
        $cipherText = substr($encryptedBinary, $ivLength);
        $decrypted = openssl_decrypt($cipherText, self::CIPHER, $key, OPENSSL_RAW_DATA, $iv);

        return $decrypted === false ? null : $decrypted;
    }

    private function formatCustomer(Customer $customer, bool $includeSensitive): array
    {
        $data = $customer->toArray();

        if ($includeSensitive) {
            $data['phone'] = $this->decryptPhone($customer->phone_encrypted);
        } else {
            unset($data['customer_acquisition_cost']);
            $data['phone'] = $customer->phone_encrypted ? '***ENCRYPTED***' : null;
        }

        return $data;
    }

    public function index(Request $request)
    {
        $limit = min(max((int) $request->input('limit', 20), 1), 100);
        $includeSensitive = $request->user()?->role === 'admin';

        $query = Customer::query();

        if ($search = $request->input('search')) {
            $query->where(function ($q) use ($search) {
                $q->where('customer_id', 'like', "%{$search}%")
                    ->orWhere('customer_name', 'like', "%{$search}%")
                    ->orWhere('customer_city', 'like', "%{$search}%");
            });
        }

        if ($segment = $request->input('segment')) {
            $query->where('customer_segment', $segment);
        }

        $paginator = $query->orderBy('customer_id')->paginate($limit);
        $paginator->getCollection()->transform(
            fn (Customer $c) => $this->formatCustomer($c, $includeSensitive)
        );

        return response()->json($paginator);
    }

    public function show(Request $request, string $id)
    {
        $customer = Customer::find($id);

        if (!$customer) {
            return response()->json(['message' => 'Customer not found'], 404);
        }

        $includeSensitive = $request->user()?->role === 'admin';

        return response()->json($this->formatCustomer($customer, $includeSensitive));
    }

    public function store(Request $request)
    {
        $validated = $request->validate([
            'customer_id' => ['required', 'string', 'max:15', 'unique:customers,customer_id'],
            'customer_name' => ['required', 'string', 'max:100'],
            'customer_age' => ['required', 'integer', 'min:1', 'max:120'],
            'gender' => ['required', 'string', 'max:15'],
            'customer_segment' => ['required', 'in:Consumer,Premium,VIP,Business'],
            'customer_city' => ['required', 'string', 'max:60'],
            'customer_state' => ['required', 'string', 'max:60'],
            'customer_country' => ['required', 'string', 'max:60'],
            'region' => ['required', 'string', 'max:20'],
            'customer_postal_code' => ['required', 'string', 'max:15'],
            'customer_acquisition_cost' => ['required', 'numeric', 'min:0'],
            'phone' => ['nullable', 'string', 'max:30'],
        ]);

        $phonePlain = $validated['phone'] ?? null;
        unset($validated['phone']);
        $validated['phone_encrypted'] = $this->encryptPhone($phonePlain);

        $customer = Customer::create($validated);

        return response()->json([
            'message' => 'Customer created',
            'data' => $this->formatCustomer($customer, true),
        ], 201);
    }

    public function update(Request $request, string $id)
    {
        $customer = Customer::find($id);

        if (!$customer) {
            return response()->json(['message' => 'Customer not found'], 404);
        }

        $validated = $request->validate([
            'customer_name' => ['sometimes', 'string', 'max:100'],
            'customer_age' => ['sometimes', 'integer', 'min:1', 'max:120'],
            'gender' => ['sometimes', 'string', 'max:15'],
            'customer_segment' => ['sometimes', 'in:Consumer,Premium,VIP,Business'],
            'customer_city' => ['sometimes', 'string', 'max:60'],
            'customer_state' => ['sometimes', 'string', 'max:60'],
            'customer_country' => ['sometimes', 'string', 'max:60'],
            'region' => ['sometimes', 'string', 'max:20'],
            'customer_postal_code' => ['sometimes', 'string', 'max:15'],
            'customer_acquisition_cost' => ['sometimes', 'numeric', 'min:0'],
            'phone' => ['nullable', 'string', 'max:30'],
        ]);

        if (array_key_exists('phone', $validated)) {
            $validated['phone_encrypted'] = $this->encryptPhone($validated['phone']);
            unset($validated['phone']);
        }

        $customer->update($validated);

        return response()->json([
            'message' => 'Customer updated',
            'data' => $this->formatCustomer($customer->fresh(), true),
        ]);
    }

    public function destroy(string $id)
    {
        $customer = Customer::find($id);

        if (!$customer) {
            return response()->json(['message' => 'Customer not found'], 404);
        }

        $customer->delete();

        return response()->json([
            'message' => 'Customer deleted',
        ]);
    }
}
